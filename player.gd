class_name Player
extends PlayerMatchNet

## The player. Owns the network-facing parts: authority setup, the synced
## state, swing and throw requests, and respawns. Applying hits,
## health and stuns live in its base class PlayerCombatNet
## (player_combat_net.gd), the grenades in PlayerSmokeNet and PlayerImpulseNet
## (player_smoke_net.gd, player_impulse_net.gd), teleports in PlayerTeleportNet, the shop in PlayerShopNet, flags,
## mints and captures in PlayerMatchNet, and the building RPCs in PlayerBuildNet
## (player_build_net.gd), all on this same node. Local-only behaviour lives in
## components (player/, building/) that never send or receive RPCs; see
## CLAUDE.md's file list.

## Server: a fall report counts while its copy of the player is this far
## (metres) above the respawn line, since that copy lags behind.
const FALL_SLACK := 2.0
const FALL_REPORT_INTERVAL := 0.25
## Owning peer: a push this recent (seconds) when a blast shows came from that blast.
const BLAST_PUSH_WINDOW := 0.1
## Server: seconds after a respawn before the player counts as at its spawn again.
const RESPAWN_SYNC_GRACE := 0.5

# Local-only components (null on peers that don't own this player, except movement).
var movement: PlayerMovement
var held_items: HeldItems
## Peers that don't own this player: hides it while it waits to respawn.
var presence: RemotePresence
var build_controller: BuildController
var teleport_step: TeleportStep
var teleport_aim: TeleportAim
var player_hud: PlayerHud
var player_input: PlayerInput
var animation: PlayerAnimation
var _fall_report_timer := 0.0
var walk_off_watch := WalkOffWatch.new()  # server only
## Server: counts respawn countdowns, so one restarted by a point (everyone
## comes back together) cancels the end of the one it replaced.
var _respawn_round := 0

# Networking Variables (Synced via MultiplayerSynchronizer)
@export var sync_position: Vector3
@export var sync_velocity: Vector3
@export var sync_rotation: float
# Only for looks, so others see it (PlayerAnimation): what is held, the latest move, the look up or down.
@export var sync_item := 0
@export var sync_act := 0
@export var sync_look := 0.0

@onready var camera: Camera3D = $Camera3D
@onready var body_mesh: Node3D = $Dummy
@onready var build_ray: RayCast3D = $Camera3D/BuildRayCast
@onready var hud: CanvasLayer = $HUD

# How the body moves (PlayerAnimation.state_for), synced
@export var playback_path: String


func _ready() -> void:
	add_to_group("players")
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
		teleport_step = TeleportStep.new(self)
		teleport_aim = TeleportAim.new(self)
		held_items = HeldItems.new($HUD/SubViewportContainer/SubViewport/HandCam/Rig_Medium/Skeleton3D)
		player_input = PlayerInput.new(self)
		animation.follow(held_items.motion)
	else:
		presence = RemotePresence.new(self)

	# Every peer builds the seed arena locally (BuildWorld.of). A joining client
	# then asks the server for the arena as it is now, builds and breaks included.
	BuildWorld.of(get_tree())
	if synchronizer.is_multiplayer_authority() and not multiplayer.is_server():
		_ask_for_world_state.call_deferred()

	if synchronizer.is_multiplayer_authority():
		body_mesh.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		player_hud = PlayerHud.new(self)
		MatchView.of(get_tree())
		TeleportView.of(get_tree())
	else:
		PlayerHud.hide_for_remote(self)
	_apply_loadout(true, SmokeThrow.PER_LIFE if free_items else 0, ImpulseThrow.PER_LIFE if free_items else 0)
	if _runs_match():
		MatchState.of(get_tree()).mint_paid.connect(_server_on_mint_paid)
	add_child(PlayerDust.new())


func _process(delta: float) -> void:
	if player_hud:
		player_hud.update(delta)
		player_input.tick(delta)


func _physics_process(delta: float) -> void:
	if _runs_match():
		_server_match_tick(delta)
	_tick_stun(delta)
	if multiplayer.is_server():
		_server_tick_protection(delta, sync_position)
		if walk_off_watch.came_back(sync_position.y, respawn_pending):
			_server_equip_more()
	_tick_capture(delta)
	if synchronizer.is_multiplayer_authority():
		movement.physics_step(delta)
		var may_capture := movement.respawn_left <= 0.0 and not player_input.blocked()
		_hold_capture(may_capture and movement.keys.key(PlayerInput.CAPTURE_KEY))
		# Update sync vars for others
		sync_position = global_position
		sync_velocity = velocity
		sync_rotation = rotation.y
		animation.update_owned()
		build_controller.tick(delta)
		var build_tool_held := held_items.equipped == HeldItems.BUILD
		build_controller.update_preview(build_tool_held)
		teleport_aim.update(HeldItems.is_teleport(held_items.equipped) and movement.respawn_left <= 0.0)
		var drag_kind := build_controller.drag_build_kind(build_tool_held)
		if not drag_kind.is_empty() and not player_input.blocked():
			_build_now(drag_kind, true)  # button held and the target moved to a new cell
		if movement.slam_cell != null:
			report_slam.rpc_id(1, movement.slam_cell)  # the server scores it
			movement.slam_cell = null
		_fall_report_timer -= delta
		if movement.has_fallen() and _fall_report_timer <= 0.0:
			report_fell.rpc_id(1)  # the server respawns us at full health
			_fall_report_timer = FALL_REPORT_INTERVAL
	else:
		animation.update_remote(delta)
		presence.tick(delta)


## The server's own player ticks the match for everyone.
func _runs_match() -> bool:
	return multiplayer.is_server() and _peer() == SeedLayout.HOST_PEER


func _input(event: InputEvent) -> void:
	if synchronizer.is_multiplayer_authority():
		var press := Keybinds.translate(event)
		if press:
			player_input.handle(press)


# Local build press: pick the placement, then ask the server to build it.
func _build_now(kind: String, dragging := false) -> void:
	held_items.equip(HeldItems.BUILD)
	if is_stunned():
		return  # any hit stuns: no building for a moment
	var p := build_controller.placement_to_build(kind, dragging)
	if p.is_empty():
		return
	if kind == BuildController.FLOOR:
		request_floor.rpc_id(1, p.pos)
	else:
		request_ramp.rpc_id(1, p.pos, p.dir)
	held_items.motion.play_build()


func _place_teleport() -> void:
	var cell: Variant = teleport_aim.place_cell()
	if cell != null and not is_stunned():
		request_place_teleport.rpc_id(1, held_items.equipped, cell)


func _lift_teleport() -> void:
	var cell: Variant = teleport_aim.lift_cell()
	if cell != null and not is_stunned():
		request_lift_teleport.rpc_id(1, cell)


# --- Network: combat --------------------------------------------------------
# Clients send requests to the server (rpc_id(1, ...)); the server validates
# and broadcasts the result. Change these only with care: see CLAUDE.md.


# A swing hits the nearest opponent in the centre-screen rectangle
# (MeleeHitArea). Only when no player is hit can it go through the teleporter aimed at
# (TeleportStep) or break the piece aimed at.
# A heavy swing stuns the player it hits and breaks a piece in one go.
func perform_attack_attempt(heavy: bool) -> void:
	var target := MeleeHitArea.find_target(self)
	if target:
		handle_hit.rpc_id(1, target.get_path(), MeleeHitArea.knockback_for(self, target), heavy)
		return
	var cell: Variant = MeleeHitArea.find_piece_cell(self)
	if cell != null and not teleport_step.hit(cell as Vector3):
		request_deletion.rpc_id(1, cell, heavy)


@rpc("any_peer", "call_local")
func handle_hit(target_path: NodePath, knockback_vector: Vector3, heavy: bool) -> void:
	if not multiplayer.is_server() or not _sender_owns_me() or not _server_can_hit():
		return
	if heavy and not _server_take_heavy():
		return
	var target_node := get_node_or_null(target_path) as Player
	if target_node == null or target_node == self:
		return
	var in_reach := global_position.distance_to(target_node.global_position) <= SERVER_REACH
	# sync_rotation is the attacker's latest reported yaw, so this checks the way it really faces.
	var facing_ok := MeleeHitArea.server_facing_ok(global_position, sync_rotation, target_node.global_position)
	var space := get_world_3d().direct_space_state
	if in_reach and facing_ok and MeleeHitArea.server_sight_ok(space, camera.global_position, target_node):
		_server_apply_hit(target_node, knockback_vector, PlayerHealth.hit_damage(has_bat), heavy)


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
	if not multiplayer.is_server() or not _sender_owns_me() or not has_bat or not _server_can_hit():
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
		bat.hit_piece.connect(_on_thrown_bat_hit_piece)


## Server only: a thrown bat hits like a swing (same damage and knockback path).
func _on_thrown_bat_hit(target: Player, bat_velocity: Vector3, pos: Vector3) -> void:
	end_thrown_bat.rpc(pos)
	_server_apply_hit(target, BatThrow.knockback_for(bat_velocity), PlayerHealth.HIT_DAMAGE, false)


## Server only: a thrown bat counts as a light hit on the piece it struck.
func _on_thrown_bat_hit_piece(cell: Vector3, pos: Vector3) -> void:
	end_thrown_bat.rpc(pos)
	_server_hit_piece(cell, false)


@rpc("authority", "call_local", "reliable")
func end_thrown_bat(pos: Vector3) -> void:
	var bat := get_node_or_null("ThrownBat") as ThrownBat
	if bat:
		bat.rest_at(pos)


# --- Network: respawning ------------------------------------------------------
# The server starts a countdown on every peer; when it ends, it tells the
# owning peer (whose movement runs there) to move the player to its spawn.


## Server only: full health now; the owning peer waits out the countdown
## (frozen, buying), then gets what it bought and moves to its spawn floor. A
## `restart` (a capture, a new match) starts the countdown over even when one is
## already running, so everyone comes back at the same time. A flag it carried drops.
func _server_respawn(restart := false, seconds := PlayerHealth.respawn_delay) -> void:
	if respawn_pending and not restart:
		return
	_server_drop_flag()
	respawn_pending = true
	_respawn_round += 1
	var round_id := _respawn_round
	health.reset()
	set_health.rpc(health.current)
	var owner_peer := synchronizer.get_multiplayer_authority()
	# To every peer: the owner freezes and counts down, the others hide the body.
	respawn_countdown.rpc(seconds)
	await get_tree().create_timer(seconds).timeout
	if round_id != _respawn_round:
		return  # restarted meanwhile: the newer countdown finishes the job
	_server_equip()
	_server_protect_spawn()
	respawn_rpc.rpc_id(owner_peer)
	# The server's copy of the player still sits where it froze (e.g. beside a
	# flag) until the owner's new position syncs: don't touch flags or take hits
	# from that stale position.
	await get_tree().create_timer(RESPAWN_SYNC_GRACE).timeout
	if round_id == _respawn_round:
		respawn_pending = false


@rpc("authority", "call_local", "reliable")
func respawn_countdown(seconds: float) -> void:
	stun_left = 0.0
	if synchronizer.is_multiplayer_authority():
		movement.respawn_left = seconds
		if player_input:
			player_input.cancel_charge()  # a throw being charged is lost; hold F again after
	else:
		presence.hide_for(seconds)


@rpc("authority", "call_local", "reliable")
func respawn_rpc() -> void:
	movement.respawn(SeedLayout.spawn_position(str(name).to_int()), SeedLayout.spawn_yaw(str(name).to_int()))
	if player_input:
		player_input.cancel_charge()


# The owning peer fell below the arena. The server checks its own (lagging)
# copy is low too, then respawns the player at full health.
@rpc("any_peer", "call_local", "reliable")
func report_fell() -> void:
	if not multiplayer.is_server() or not _sender_owns_me():
		return
	if sync_position.y < PlayerMovement.RESPAWN_Y + FALL_SLACK:
		_server_respawn()


func _on_knocked_back() -> void:
	movement.start_knockback()  # local only: lets the push carry before input takes over again


func _server_yaw() -> float:
	return sync_rotation


func _server_position() -> Vector3:
	return sync_position


func _set_slides_left(count: int) -> void:
	movement.slide.left = count


func _add_slides(count: int) -> void:
	movement.slide.left += count


func _held_items_or_null() -> HeldItems:
	return held_items


## The blue arc on this peer's own HUD if the blast reached its player.
func _on_impulse_blast(pos: Vector3) -> void:
	for node: Node in get_tree().get_nodes_in_group("players"):
		var p := node as Player
		if p.player_hud and ImpulseThrow.push_for(pos, p.global_position) != Vector3.ZERO:
			p.player_hud.hit_feedback.on_impulse(pos)
		if p.synchronizer.is_multiplayer_authority() and p._just_blasted(pos):
			if p == self:
				p.movement.walk_off.pushed_itself()
			p.movement.keep_momentum(p == self and ImpulseThrow.is_underfoot(pos, p.global_position))


## Owning peer: the server judged the blast on its own copy of the player, so
## what counts is that its push arrived just now (it is sent right before the
## blast), not our exact distance from it.
func _just_blasted(pos: Vector3) -> bool:
	var pushed_for := PlayerMovement.KNOCKBACK_TIME - movement.knockback_timer
	return pushed_for < BLAST_PUSH_WINDOW and pos.distance_to(global_position) < ImpulseThrow.RADIUS * 3.0


func _on_stunned() -> void:
	animation.struck()
	if player_input and is_heavy_stunned():
		player_input.cancel_charge()
