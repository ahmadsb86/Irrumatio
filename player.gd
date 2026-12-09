class_name Player
extends PlayerBuildNet

## The player. Owns the network-facing parts: authority setup, the synced
## state, and the combat RPCs (hits, throws, knockback, health). The building
## RPCs live in the base class, PlayerBuildNet (player_build_net.gd), on this
## same node. Local-only behaviour lives in components (player/, building/)
## that never send or receive RPCs; see CLAUDE.md's file list.

## Server: a fall report counts while its copy of the player is this far
## (metres) above the respawn line, since that copy lags behind.
const FALL_SLACK := 2.0
const FALL_REPORT_INTERVAL := 0.25
## Server: seconds after a respawn before the player counts as at its spawn again.
const RESPAWN_SYNC_GRACE := 0.5
## Other peers: a hidden player shows again once its synced position is this
## close (metres) to its spawn, or SHOW_TIMEOUT seconds after the countdown.
const SPAWN_NEAR := 1.0
const SHOW_TIMEOUT := 1.0

# Local-only components (null on peers that don't own this player, except movement).
var movement: PlayerMovement
var held_items: HeldItems
var build_controller: BuildController
var player_hud: PlayerHud
var player_input: PlayerInput
var animation: PlayerAnimation
## On every peer; only the server changes it (see _take_hit_damage).
var health := PlayerHealth.new()
## Server and owning peer: false from throwing the bat until respawning
## (fists until then). Changed only by spawn_thrown_bat and respawns.
var has_bat := true
var _fall_report_timer := 0.0
## Points scored by landing on the opponent's spawn floor (the server decides, set_points shares it).
var points := 0
## Server: true from a death / score / fall until the respawn countdown ends.
var respawn_pending := false
## Peers that don't own this player: seconds left of its respawn countdown
## while its body is hidden (INF when shown).
var _hidden_left := INF
## The body's own collision layer, put back when it shows again.
var _layer := 0

# Networking Variables (Synced via MultiplayerSynchronizer)
@export var sync_position: Vector3
@export var sync_velocity: Vector3
@export var sync_rotation: float

@onready var camera: Camera3D = $Camera3D
@onready var body_mesh: Node3D = $Dummy
@onready var synchronizer: MultiplayerSynchronizer = $MultiplayerSynchronizer
@onready var build_ray: RayCast3D = $Camera3D/BuildRayCast
@onready var hud: CanvasLayer = $HUD

# Animation control
const STATE_MACHINE_PLAYBACK := "parameters/StateMachine/playback"
# Use the full path through the BlendTree to the StateMachine
@onready var playback: AnimationNodeStateMachinePlayback = $Dummy/AnimationTree.get(STATE_MACHINE_PLAYBACK)
@onready var hand_cam_tree: AnimationTree = $HUD/SubViewportContainer/SubViewport/HandCam/AnimationTree
@onready var hand_cam_playback: AnimationNodeStateMachinePlayback = hand_cam_tree.get(STATE_MACHINE_PLAYBACK)

# Variable to sync animation state across network
@export var playback_path: String


func _ready() -> void:
	add_to_group("players")
	_layer = collision_layer
	var peer_id := str(name).to_int()
	global_position = SeedLayout.spawn_position(peer_id)
	rotation.y = SeedLayout.spawn_yaw(peer_id)
	sync_position = global_position
	build_ray.add_exception(self)  # Ignore own body

	# Set authority based on node name (assigned in Main.gd)
	# A dev-only replay (--replay) runs both players in one offline process, so it owns both.
	synchronizer.set_multiplayer_authority(1 if ReplayDriver.active else str(name).to_int())
	camera.current = synchronizer.is_multiplayer_authority()
	movement = PlayerMovement.new(self, camera, hud)
	animation = PlayerAnimation.new(self)
	if synchronizer.is_multiplayer_authority():
		build_controller = BuildController.new(self, build_ray)
		held_items = HeldItems.new($HUD/SubViewportContainer/SubViewport/HandCam/Rig_Medium/Skeleton3D)
		player_input = PlayerInput.new(self)

	# Every peer builds the seed arena locally (BuildWorld.of). A joining client
	# then asks the server for the arena as it is now, builds and breaks included.
	BuildWorld.of(get_tree())
	if synchronizer.is_multiplayer_authority() and not multiplayer.is_server():
		_ask_for_world_state.call_deferred()

	if synchronizer.is_multiplayer_authority():
		body_mesh.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player_hud = PlayerHud.new(self)
	else:
		PlayerHud.hide_for_remote(self)


func _process(delta: float) -> void:
	if player_hud:
		player_hud.update(delta)
		player_input.tick(delta)


func _physics_process(delta: float) -> void:
	if multiplayer.is_server():
		_server_check_score()
	if synchronizer.is_multiplayer_authority():
		movement.physics_step(delta)
		# Update sync vars for others
		sync_position = global_position
		sync_velocity = velocity
		sync_rotation = rotation.y
		animation.update_owned()
		build_controller.tick(delta)
		var build_tool_held := held_items.equipped == HeldItems.BUILD
		build_controller.update_preview(build_tool_held)
		var drag_kind := build_controller.drag_build_kind(build_tool_held)
		if not drag_kind.is_empty():
			_build_now(drag_kind)  # button held and the target moved to a new cell
		if movement.slam_cell != null:
			report_slam.rpc_id(1, movement.slam_cell)  # the server scores it
			movement.slam_cell = null
		_fall_report_timer -= delta
		if movement.has_fallen() and _fall_report_timer <= 0.0:
			report_fell.rpc_id(1)  # the server respawns us at full health
			_fall_report_timer = FALL_REPORT_INTERVAL
	else:
		animation.update_remote(delta)
		_tick_remote_respawn(delta)


func _input(event: InputEvent) -> void:
	if synchronizer.is_multiplayer_authority():
		player_input.handle(event)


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


# --- Network: combat --------------------------------------------------------
# Clients send requests to the server (rpc_id(1, ...)); the server validates
# and broadcasts the result. Change these only with care: see CLAUDE.md.


# A swing hits the nearest opponent in the centre-screen rectangle
# (MeleeHitArea). Only when no player is hit can it break the piece aimed at.
func perform_attack_attempt() -> void:
	var target := MeleeHitArea.find_target(self)
	if target:
		handle_hit.rpc_id(1, target.get_path(), MeleeHitArea.knockback_for(self, target))
		return
	var cell: Variant = MeleeHitArea.find_piece_cell(self)
	if cell != null:
		request_deletion.rpc_id(1, cell)


@rpc("any_peer", "call_local")
func handle_hit(target_path: NodePath, knockback_vector: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	var target_node := get_node_or_null(target_path) as Player
	if target_node == null or target_node == self:
		return
	var in_reach := global_position.distance_to(target_node.global_position) <= SERVER_REACH
	# sync_rotation is the attacker's latest reported yaw, so this checks the way it really faces.
	if in_reach and MeleeHitArea.server_facing_ok(global_position, sync_rotation, target_node.global_position):
		_server_apply_hit(target_node, knockback_vector, PlayerHealth.hit_damage(has_bat))


## Server only: the one path every hit (swing or thrown bat) takes.
func _server_apply_hit(target: Player, knockback_vector: Vector3, damage: float) -> void:
	# Knockback runs where the target's movement runs: its owning peer (the
	# synchronizer's authority; the player node's own authority is always 1).
	if target.respawn_pending:
		return
	var owner_peer := target.synchronizer.get_multiplayer_authority()
	var push := knockback_vector.limit_length(MeleeHitArea.KNOCKBACK_STRENGTH)  # never trust the client's size
	push *= PlayerHealth.knockback_multiplier(target.health.current)  # hurt players fly further
	if SlamRule.slams(target.global_position, push, BuildWorld.of(get_tree()).registry):
		damage += SlamRule.SLAM_DAMAGE  # a build blocks the knockback: slammed into it
	target.receive_knockback_rpc.rpc_id(owner_peer, push)
	target._take_hit_damage(damage)
	play_hit_effects.rpc(target.global_position)


# --- Network: throwing the bat --------------------------------------------------
# The owner asks; the server checks it still has the bat and the direction,
# picks the speed, and tells every peer to fly the same parabola. Only the
# server's copy looks for players (ThrownBat) and ends the bat everywhere.


## Owning peer: throw the bat with this much charge (0..1).
func _throw_bat(charge: float) -> void:
	var direction := -camera.global_basis.z
	request_throw.rpc_id(1, camera.global_position + direction * BatThrow.FORWARD_OFFSET, direction, charge)


@rpc("any_peer", "call_local", "reliable")
func request_throw(origin: Vector3, direction: Vector3, charge: float) -> void:
	if not multiplayer.is_server() or not _sender_owns_me() or not has_bat:
		return
	if not is_finite(charge) or not BatThrow.server_direction_ok(direction, sync_rotation):
		return
	var start := BatThrow.server_origin(origin, camera.global_position)
	spawn_thrown_bat.rpc(start, BatThrow.launch_velocity(direction, charge))


@rpc("authority", "call_local", "reliable")
func spawn_thrown_bat(origin: Vector3, velocity: Vector3) -> void:
	has_bat = false
	if held_items:
		held_items.set_has_bat(false)
	var old := get_node_or_null("ThrownBat")
	if old:
		old.free()  # a bat from before the last respawn, still lying around
	var bat := ThrownBat.new()
	bat.name = "ThrownBat"
	add_child(bat)
	bat.launch(self, origin, velocity, multiplayer.is_server())
	if multiplayer.is_server():
		bat.hit_player.connect(_on_thrown_bat_hit)
		bat.landed.connect(func(pos: Vector3) -> void: end_thrown_bat.rpc(pos))


## Server only: a thrown bat hits like a swing (same damage and knockback path).
func _on_thrown_bat_hit(target: Player, bat_velocity: Vector3, pos: Vector3) -> void:
	end_thrown_bat.rpc(pos)
	_server_apply_hit(target, BatThrow.knockback_for(bat_velocity), PlayerHealth.HIT_DAMAGE)


@rpc("authority", "call_local", "reliable")
func end_thrown_bat(pos: Vector3) -> void:
	var bat := get_node_or_null("ThrownBat") as ThrownBat
	if bat:
		bat.rest_at(pos)


# --- Network: health ----------------------------------------------------------
# Only the server changes health. It broadcasts the new value (set_health) and,
# on death, tells the owning peer to respawn (its movement runs there).


## Server only: take damage, then share the result; at 0 the player respawns
## at full health.
func _take_hit_damage(amount: float) -> void:
	if not multiplayer.is_server():
		return
	if health.take_damage(amount):
		_server_respawn()
	set_health.rpc(health.current)


## Server only: full health and the bat back now; the owning peer waits out
## the countdown (frozen), then moves the player to its spawn floor.
func _server_respawn() -> void:
	if respawn_pending:
		return
	respawn_pending = true
	health.reset()
	has_bat = true
	var owner_peer := synchronizer.get_multiplayer_authority()
	# To every peer: the owner freezes and counts down, the others hide the body.
	respawn_countdown.rpc(PlayerHealth.RESPAWN_DELAY)
	await get_tree().create_timer(PlayerHealth.RESPAWN_DELAY).timeout
	respawn_rpc.rpc_id(owner_peer)
	# The server's copy of the player still sits where it froze (e.g. on the
	# opponent's spawn floor) until the owner's new position syncs: don't score
	# or take hits from that stale position.
	await get_tree().create_timer(RESPAWN_SYNC_GRACE).timeout
	respawn_pending = false


@rpc("authority", "call_local", "reliable")
func respawn_countdown(seconds: float) -> void:
	if synchronizer.is_multiplayer_authority():
		movement.respawn_left = seconds
	else:
		_hidden_left = seconds
		_set_present(false)


## Peers that don't own this player: once the countdown is over, show the body
## again when its synced position is back at its spawn (or after a timeout).
func _tick_remote_respawn(delta: float) -> void:
	if _hidden_left == INF:
		return
	_hidden_left -= delta
	var at_spawn := sync_position.distance_to(SeedLayout.spawn_position(str(name).to_int())) < SPAWN_NEAR
	if (_hidden_left <= 0.0 and at_spawn) or _hidden_left < -SHOW_TIMEOUT:
		_hidden_left = INF
		_set_present(true)


## Shows or hides this player's body and collision (others can't bump or hit it).
func _set_present(present: bool) -> void:
	body_mesh.visible = present
	collision_layer = _layer if present else 0


# --- Network: scoring ----------------------------------------------------------
# The server alone decides: a player standing on the opponent's spawn floor
# (judged from its synced position) scores, then respawns at its own spawn.


func _server_check_score() -> void:
	if respawn_pending:
		return
	var opponent_floor := SeedLayout.opponent_spawn_cell(str(name).to_int())
	if PlayerScore.stands_on(opponent_floor, sync_position, sync_velocity.y):
		set_points.rpc(points + 1)
		for p: Player in get_tree().get_nodes_in_group("players"):
			p._server_respawn()  # a point resets everyone to their spawn


@rpc("authority", "call_local", "reliable")
func set_points(value: int) -> void:
	points = value


@rpc("authority", "call_local", "reliable")
func set_health(value: float) -> void:
	health.current = value


@rpc("authority", "call_local", "reliable")
func respawn_rpc() -> void:
	movement.respawn(SeedLayout.spawn_position(str(name).to_int()), SeedLayout.spawn_yaw(str(name).to_int()))
	has_bat = true
	if held_items:
		held_items.set_has_bat(true)


# The owning peer fell below the arena. The server checks its own (lagging)
# copy is low too, then respawns the player at full health.
@rpc("any_peer", "call_local", "reliable")
func report_fell() -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	if sync_position.y < PlayerMovement.RESPAWN_Y + FALL_SLACK:
		_server_respawn()
		set_health.rpc(health.current)


# The owning peer saw its knocked-back player slam into a build. The server
# only scores it right after a real hit, once, near that piece (PlayerHealth).
@rpc("any_peer", "call_local", "reliable")
func report_slam(cell: Vector3) -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	var damage := health.slam_damage_for(cell, global_position, BuildWorld.of(get_tree()))
	if damage > 0.0:
		_take_hit_damage(damage)


@rpc("authority", "call_local", "reliable")
func receive_knockback_rpc(strength_vector: Vector3) -> void:
	velocity += strength_vector
	movement.start_knockback()  # local only: lets the push carry before input takes over again
