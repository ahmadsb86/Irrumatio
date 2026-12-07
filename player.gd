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

# Building tracker: registry key (Vector3) -> "floor" or "ramp:x,y,z".
# Every peer keeps its own copy, updated by spawn_* / delete_node.
var building_registry: Dictionary = {}

var can_attack: bool = true

# Settings
var sens: float = 0.1
var particle_scene: PackedScene = preload("res://HitParticles.tscn")
var floor_scene: PackedScene = preload("res://floor.tscn")
var ramp_scene: PackedScene = preload("res://Ramp.tscn")

# Local-only components (null on peers that don't own this player, except movement).
var movement: PlayerMovement
var debug_hud: DebugHud
var held_items: HeldItems
var build_controller: BuildController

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

	for pos: Vector3 in SeedLayout.PIECES:
		building_registry[pos] = SeedLayout.PIECES[pos]

	if synchronizer.is_multiplayer_authority():
		for pos: Vector3 in building_registry:
			var data: PackedStringArray = (building_registry[pos] as String).split(":")
			var type: String = data[0]

			if type == "floor":
				spawn_floor.rpc(pos)
			elif type == "ramp":
				# Convert the "1,0,0" string back into a Vector3
				var dir_parts: PackedStringArray = data[1].split(",")
				var dir_vec := Vector3(float(dir_parts[0]), float(dir_parts[1]), float(dir_parts[2]))
				spawn_ramp.rpc(pos, dir_vec)

	if synchronizer.is_multiplayer_authority():
		body_mesh.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		hud.show()
		debug_hud = DebugHud.new(hud)
	else:
		hud.hide()


func _process(delta: float) -> void:
	if debug_hud:
		debug_hud.update(delta, velocity, movement.bhop_count)


func _physics_process(delta: float) -> void:
	if synchronizer.is_multiplayer_authority():
		movement.physics_step(delta)
		# Update sync vars for others
		sync_position = global_position
		sync_velocity = velocity
		sync_rotation = rotation.y
		_update_animations()
		build_controller.tick(delta)
		build_controller.update_preview(held_items.equipped == HeldItems.BUILD)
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
	# Check registry for any building at the snapped coordinate
	for existing_pos: Vector3 in building_registry.keys():
		if existing_pos.distance_to(target_pos) < 0.1:
			return true
	return false


# --- Network: combat, building, deletion ------------------------------------
# Clients send requests to the server (rpc_id(1, ...)); the server validates
# and broadcasts the result. Change these only with care: see CLAUDE.md.


func perform_attack_attempt() -> void:
	if build_ray.is_colliding():
		var target := build_ray.get_collider() as Node3D
		if target.is_in_group("buildable"):
			request_deletion.rpc_id(1, target.get_path())
			return
		if target is CharacterBody3D and target.has_method("receive_knockback_rpc"):
			var knockback_strength: float = 20
			var dir: Vector3 = (target.global_position - global_position).normalized()
			var knockback_vector: Vector3 = (dir + Vector3(0, 0.5, 0)).normalized() * knockback_strength
			handle_hit.rpc_id(1, target.get_path(), knockback_vector)


@rpc("any_peer", "call_local")
func handle_hit(target_path: NodePath, knockback_vector: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var target_node := get_node(target_path) as Player
	if target_node and global_position.distance_to(target_node.global_position) <= SERVER_REACH:
		target_node.receive_knockback_rpc.rpc_id(target_node.get_multiplayer_authority(), knockback_vector)
		play_hit_effects.rpc(target_node.global_position)


@rpc("authority", "call_local", "reliable")
func receive_knockback_rpc(strength_vector: Vector3) -> void:
	velocity += strength_vector


@rpc("authority", "call_local", "unreliable")
func play_hit_effects(pos: Vector3) -> void:
	var p := particle_scene.instantiate() as Node3D
	get_tree().root.add_child(p)
	p.global_position = pos


@rpc("any_peer", "call_local")
func request_floor(pos: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var dist: float = global_position.distance_to(pos)
	if dist <= SERVER_REACH + 2.0:
		spawn_floor.rpc(pos)


@rpc("any_peer", "call_local")
func request_ramp(pos: Vector3, dir: Vector3) -> void:
	if not multiplayer.is_server():
		return
	var dist: float = global_position.distance_to(pos)
	if dist <= SERVER_REACH + 2.0:
		spawn_ramp.rpc(pos, dir)


@rpc("authority", "call_local", "reliable")
func spawn_floor(pos: Vector3) -> void:
	var f := floor_scene.instantiate() as Node3D
	get_tree().root.add_child(f)
	f.global_position = pos
	f.add_to_group("buildable")
	building_registry[pos] = "floor"  # Registry Update


@rpc("authority", "call_local", "reliable")
func spawn_ramp(pos: Vector3, dir: Vector3) -> void:
	var f := ramp_scene.instantiate() as Node3D
	get_tree().root.add_child(f)
	f.global_position = pos
	if dir.x > 0:
		f.rotation.y = deg_to_rad(180)
	if dir.x < 0:
		f.rotation.y = deg_to_rad(0)
	if dir.z > 0:
		f.rotation.y = deg_to_rad(90)
	if dir.z < 0:
		f.rotation.y = deg_to_rad(270)

	f.add_to_group("buildable")
	building_registry[pos] = "ramp:%d,%d,%d" % [dir.x, dir.y, dir.z]


@rpc("any_peer", "call_local")
func request_deletion(target_path: NodePath) -> void:
	if not multiplayer.is_server():
		return
	var target_node := get_node_or_null(target_path) as Node3D
	if target_node and global_position.distance_to(target_node.global_position) <= SERVER_REACH + 2.0:
		delete_node.rpc(target_path)


@rpc("authority", "call_local", "reliable")
func delete_node(target_path: NodePath) -> void:
	var target_node := get_node_or_null(target_path) as Node3D
	if target_node:
		# Remove from registry before deletion
		building_registry.erase(target_node.global_position)
		play_hit_effects(target_node.global_position)
		target_node.queue_free()


func print_building_registry() -> void:
	print("\n--- COPY START ---")
	for pos: Vector3 in building_registry:
		var type: String = building_registry[pos]
		# Formats the Vector3 and String into copy-pasteable code
		print('building_registry[Vector3(%d, %d, %d)] = "%s"' % [pos.x, pos.y, pos.z, type])
	print("--- COPY END ---\n")
