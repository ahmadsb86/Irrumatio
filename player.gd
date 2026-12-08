class_name Player
extends CharacterBody3D

## The player. Owns the network-facing parts: authority setup, the synced
## state, and every RPC (hits, knockback, building, deletion). Local-only
## behaviour lives in components that never send or receive RPCs:
##   PlayerMovement (player/player_movement.gd)  - movement for the owning peer
##   DebugHud       (player/debug_hud.gd)        - FPS / speed / bhop labels
##   HeldItems      (player/held_items.gd)       - bat and build tool in hand
##   BuildController (building/build_controller.gd) - build targeting + preview

const SERVER_REACH := 4.5

# Building tracker: grid cell (Vector3) -> "floor" or "ramp:x,y,z". One shared
# copy per machine (BuildWorld), updated only by spawn_* / delete_piece.
var building_registry: Dictionary:
	get:
		return BuildWorld.of(get_tree()).registry

var can_attack: bool = true

# Settings
var sens: float = 0.1
var particle_scene: PackedScene = preload("res://HitParticles.tscn")

# Local-only components (null on peers that don't own this player, except movement).
var movement: PlayerMovement
var debug_hud: DebugHud
var held_items: HeldItems
var build_controller: BuildController
var hit_box_overlay: HitBoxOverlay
var knockback_vignette: KnockbackVignette

# Networking Variables (Synced via MultiplayerSynchronizer)
@export var sync_position: Vector3
@export var sync_velocity: Vector3
@export var sync_rotation: float

@onready var camera: Camera3D = $Camera3D
@onready var body_mesh: Node3D = $Dummy
@onready var synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer
@onready var build_ray: RayCast3D = $Camera3D/BuildRayCast
@onready var hud: CanvasLayer = $HUD
@onready var ground_cast: RayCast3D = $GroundCast

# Animation control
const STATE_MACHINE_PLAYBACK := "parameters/StateMachine/playback"
@onready var anim_tree: AnimationTree = $Dummy/AnimationTree
# Use the full path through the BlendTree to the StateMachine
@onready var playback: AnimationNodeStateMachinePlayback = $Dummy/AnimationTree.get(STATE_MACHINE_PLAYBACK)
@onready var hand_cam_anim_tree: AnimationTree = $Dummy/AnimationTree
@onready var hand_cam_tree: AnimationTree = $HUD/SubViewportContainer/SubViewport/HandCam/AnimationTree
@onready var hand_cam_playback: AnimationNodeStateMachinePlayback = hand_cam_tree.get(STATE_MACHINE_PLAYBACK)

# Variable to sync animation state across network
@export var playback_path: String


func _ready() -> void:
	add_to_group("players")
	build_ray.add_exception(self)  # Ignore own body

	# Set authority based on node name (assigned in Main.gd)
	synchronizer.set_multiplayer_authority(str(name).to_int())
	camera.current = synchronizer.is_multiplayer_authority()
	movement = PlayerMovement.new(self, camera, hud)
	if synchronizer.is_multiplayer_authority():
		build_controller = BuildController.new(self, build_ray)
		held_items = HeldItems.new($HUD/SubViewportContainer/SubViewport/HandCam/Rig_Medium/Skeleton3D)

	# Every peer builds the seed arena locally (BuildWorld.of). A joining client
	# then asks the server for the arena as it is now, builds and breaks included.
	BuildWorld.of(get_tree())
	if synchronizer.is_multiplayer_authority() and not multiplayer.is_server():
		_ask_for_world_state.call_deferred()

	if synchronizer.is_multiplayer_authority():
		body_mesh.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		hud.show()
		debug_hud = DebugHud.new(hud)
		hit_box_overlay = HitBoxOverlay.new()
		hud.add_child(hit_box_overlay)
		knockback_vignette = KnockbackVignette.new()
		hud.add_child(knockback_vignette)
	else:
		hud.hide()
		_hide_hand_cam_rig()


# The first-person arm rig lives in the HUD's SubViewport, which shares the main
# World3D, and a CanvasLayer cuts it off from the player's transform. So every
# player's rig sits at the same spot in the world, and the local HandCam drew
# the other players' (unanimated) arms on top of its own. Only the owner needs it.
func _hide_hand_cam_rig() -> void:
	($HUD/SubViewportContainer/SubViewport/HandCam/Rig_Medium as Node3D).visible = false
	($HUD/SubViewportContainer/SubViewport as SubViewport).render_target_update_mode = SubViewport.UPDATE_DISABLED


func _process(delta: float) -> void:
	if debug_hud:
		debug_hud.update(delta, velocity, movement.bhop_count)
	if knockback_vignette:
		knockback_vignette.update(delta, movement.knocked_back)


func _physics_process(delta: float) -> void:
	if synchronizer.is_multiplayer_authority():
		movement.physics_step(delta)
		# Update sync vars for others
		sync_position = global_position
		sync_velocity = velocity
		sync_rotation = rotation.y
		_update_animations()
		build_controller.tick(delta)
		var build_tool_held := held_items.equipped == HeldItems.BUILD
		build_controller.update_preview(build_tool_held)
		var drag_kind := build_controller.drag_build_kind(build_tool_held)
		if not drag_kind.is_empty():
			_build_now(drag_kind)  # button held and the target moved to a new cell
		hit_box_overlay.visible = held_items.equipped == HeldItems.BAT
	else:
		_handle_remote_interpolation(delta)
		_sync_remote_animations()


func _update_animations() -> void:
	# 1. Determine the movement state
	var local_dir: Vector3 = velocity.rotated(Vector3.UP, -rotation.y)

	if not is_on_floor():
		if velocity.y > 0:
			playback.travel("jump_start")
		else:
			playback.travel("jump_idle")
	elif movement.is_sliding:
		playback.travel("slice")
	elif velocity.length() > 0.1:
		# Directional movement logic based on local velocity
		if abs(local_dir.x) > abs(local_dir.z):
			playback.travel("right" if local_dir.x > 0 else "left")
		else:
			playback.travel("back" if local_dir.z > 0 else "forward")
	else:
		playback.travel("idle")

	# 2. Update the sync variable for other clients
	playback_path = playback.get_current_node()


func _sync_remote_animations() -> void:
	# Non-owners use the synced path to play animations locally
	if playback.get_current_node() != playback_path:
		playback.travel(playback_path)


func _handle_remote_interpolation(delta: float) -> void:
	# Dead Reckoning: Keep moving in last known velocity
	global_position += sync_velocity * delta
	# Interpolate to actual server position
	global_position = global_position.lerp(sync_position, 15.0 * delta)
	rotation.y = lerp_angle(rotation.y, sync_rotation, 15.0 * delta)


func _input(event: InputEvent) -> void:
	if not synchronizer.is_multiplayer_authority():
		return

	var key := event as InputEventKey
	var mouse_button := event as InputEventMouseButton
	var mouse_motion := event as InputEventMouseMotion

	if key and key.is_pressed() and key.keycode == KEY_ESCAPE:
		var was_visible := Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if was_visible else Input.MOUSE_MODE_VISIBLE

	if mouse_motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		rotate_y(-deg_to_rad(mouse_motion.relative.x) * sens)
		var change: float = -deg_to_rad(mouse_motion.relative.y) * sens
		camera.rotation.x = clampf(camera.rotation.x + change, deg_to_rad(-89.9), deg_to_rad(89.9))

	if key and key.is_pressed() and key.keycode == KEY_P:
		print_building_registry()
	DebugKnockback.handle_input(event, self)  # DEBUG: K knocks you back; strip with player/debug_knockback.gd

	# Item switching: 1 = bat, 2 = build tool, mouse wheel toggles.
	if key and key.is_pressed() and not key.echo:
		if key.keycode == KEY_1:
			held_items.equip(HeldItems.BAT)
		elif key.keycode == KEY_2:
			held_items.equip(HeldItems.BUILD)
	if (
		mouse_button
		and mouse_button.pressed
		and (mouse_button.button_index == MOUSE_BUTTON_WHEEL_UP or mouse_button.button_index == MOUSE_BUTTON_WHEEL_DOWN)
	):
		held_items.toggle()

	# Floor / ramp buttons: switch to the build tool and build right away.
	if event.is_action_pressed("floor"):
		_build_now(BuildController.FLOOR)
	elif event.is_action_pressed("ramp"):
		_build_now(BuildController.RAMP)
	elif event.is_action_pressed("attack"):
		if held_items.equipped == HeldItems.BUILD:
			_build_now(build_controller.last_build)  # primary click with the build tool builds the selected piece
		elif can_attack:
			hand_cam_playback.travel("slice")
			can_attack = false  # "Lock" the attack
			perform_attack_attempt()
			# Wait for 0.5 seconds then "Unlock"
			await get_tree().create_timer(0.5).timeout
			can_attack = true


# Local build press: pick the placement, then ask the server to build it.
func _build_now(kind: String) -> void:
	held_items.equip(HeldItems.BUILD)
	var p := build_controller.placement_to_build(kind)
	if p.is_empty():
		return
	if kind == BuildController.FLOOR:
		request_floor.rpc_id(1, p.pos)
	else:
		request_ramp.rpc_id(1, p.pos, p.dir)


func is_buildable_at_location(target_pos: Vector3) -> bool:
	return BuildWorld.of(get_tree()).has_piece(target_pos)


# --- Network: combat, building, deletion ------------------------------------
# Clients send requests to the server (rpc_id(1, ...)); the server validates
# and broadcasts the result. Change these only with care: see CLAUDE.md.


# A swing hits the nearest opponent in the centre-screen rectangle
# (MeleeHitArea). Only when no player is hit can it break the piece aimed at.
func perform_attack_attempt() -> void:
	var target := MeleeHitArea.find_target(self)
	if target:
		handle_hit.rpc_id(1, target.get_path(), MeleeHitArea.knockback_for(self, target))
		return
	if build_ray.is_colliding():
		var cell: Variant = BuildWorld.piece_cell(build_ray.get_collider())
		if cell != null:
			request_deletion.rpc_id(1, cell)


# True when the RPC being handled was sent by the peer that owns this player,
# so a client can't act through another player's node (and their position).
func _sender_owns_me() -> bool:
	return multiplayer.get_remote_sender_id() == str(name).to_int()


@rpc("any_peer", "call_local")
func handle_hit(target_path: NodePath, knockback_vector: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	var target_node := get_node_or_null(target_path) as Player
	if target_node == null or target_node == self:
		return
	if global_position.distance_to(target_node.global_position) <= SERVER_REACH:
		# Knockback runs where the target's movement runs: its owning peer (the
		# synchronizer's authority; the player node's own authority is always 1).
		var owner_peer := target_node.synchronizer.get_multiplayer_authority()
		var push := knockback_vector.limit_length(MeleeHitArea.KNOCKBACK_STRENGTH)  # never trust the client's size
		target_node.receive_knockback_rpc.rpc_id(owner_peer, push)
		play_hit_effects.rpc(target_node.global_position)


@rpc("authority", "call_local", "reliable")
func receive_knockback_rpc(strength_vector: Vector3) -> void:
	velocity += strength_vector
	movement.start_knockback()  # local only: lets the push carry before input takes over again


@rpc("authority", "call_local", "unreliable")
func play_hit_effects(pos: Vector3) -> void:
	var p := particle_scene.instantiate() as Node3D
	get_tree().root.add_child(p)
	p.global_position = pos


@rpc("any_peer", "call_local")
func request_floor(pos: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	pos = BuildWorld.cell_of(pos)
	var in_reach := global_position.distance_to(pos) <= SERVER_REACH + 2.0
	if in_reach and PlacementRules.is_allowed(PlacementRules.FLOOR, pos, Vector3.ZERO, building_registry):
		spawn_floor.rpc(pos)


@rpc("any_peer", "call_local")
func request_ramp(pos: Vector3, dir: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	pos = BuildWorld.cell_of(pos)
	var in_reach := global_position.distance_to(pos) <= SERVER_REACH + 2.0
	if in_reach and PlacementRules.is_allowed(PlacementRules.RAMP, pos, dir, building_registry):
		spawn_ramp.rpc(pos, dir.round())


@rpc("authority", "call_local", "reliable")
func spawn_floor(pos: Vector3) -> void:
	BuildWorld.of(get_tree()).add_piece(pos, PlacementRules.FLOOR)


@rpc("authority", "call_local", "reliable")
func spawn_ramp(pos: Vector3, dir: Vector3) -> void:
	BuildWorld.of(get_tree()).add_piece(pos, BuildWorld.ramp_type(dir))


# Pieces are addressed by grid cell, which is the same on every peer.
@rpc("any_peer", "call_local")
func request_deletion(cell: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	var piece := BuildWorld.of(get_tree()).piece_at(cell)
	if piece and global_position.distance_to(piece.global_position) <= SERVER_REACH + 2.0:
		delete_piece.rpc(BuildWorld.cell_of(cell))


@rpc("authority", "call_local", "reliable")
func delete_piece(cell: Vector3) -> void:
	var world := BuildWorld.of(get_tree())
	var piece := world.piece_at(cell)
	if piece:
		play_hit_effects(piece.global_position)
	world.remove_piece(cell)


func _ask_for_world_state() -> void:
	request_world_state.rpc_id(1)


# A client that just joined asks for the arena as the server has it now.
@rpc("any_peer", "reliable")
func request_world_state() -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	receive_world_state.rpc_id(multiplayer.get_remote_sender_id(), building_registry)


@rpc("authority", "reliable")
func receive_world_state(pieces: Dictionary) -> void:
	BuildWorld.of(get_tree()).apply_snapshot(pieces)


func print_building_registry() -> void:
	BuildWorld.of(get_tree()).print_layout()
