class_name PlayerMovement
extends RefCounted

## Local movement for the player this peer controls: walking, sliding,
## bunny-hopping, drifting, jump, gravity, respawn and the speed FOV effect.
## Runs only on the owning peer (called from player.gd's authority branch).
## It never touches networking; player.gd copies the result into the sync vars.

## Emitted after respawn() puts the player back at spawn (owning peer).
signal respawned
## The body touched ground after being in the air, falling at `speed` (m/s) just before.
signal landed(speed: float)
## A jump started.
signal jumped
## A bought slide started, toward `direction`.
signal slid(direction: Vector3)

const GRAVITY := 15.0
const SPEED := 2.8
const JUMP_VELOCITY := 4.0
const RESPAWN_Y := -10.0
## Temporarily off: the shift drift.
const DRIFT_ENABLED := false

## How fast (a second) the keys bring the body to the speed they ask for, on the ground
## and in the air. The lower the one in the air, the harder it is to strafe there.
const GROUND_CONTROL := 100.0
const AIR_CONTROL := 14.0

# Bunny-hop
## Extra speed per consecutive hop (normal). All of them make 3.82 m/s, 8.55 mph on the
## speedometer: 0.5 mph more than before (Haiqa, 2027-01-01).
const BHOP_BOOST_PER_HOP := 0.2047
const BHOP_DRIFT_BOOST_PER_HOP := 0.25  # extra speed per consecutive hop (drifting)
const BHOP_MAX_HOPS := 5  # cap so speed can't grow forever
const BHOP_GROUND_WINDOW := 0.12  # max time on ground to still count as a quick hop

# Drift
const DRIFT_TURN_RATE := 4.0  # how fast drift_dir tracks the held direction
## After a bat hit: for this long, movement input only nudges the velocity, so
## the knockback actually carries the player instead of being cancelled at once.
const KNOCKBACK_TIME := 0.35
const KNOCKBACK_CONTROL := 0.05  # share of the normal input weight while knocked back

## Seconds left of the respawn countdown (owning peer); movement is frozen until 0.
var respawn_left := 0.0
## Horizontal speed (m/s) the body really moved at in the last physics step:
## its change of position, not the velocity it asked for, so pushing into a
## wall or a build reads as standing still (the HUD's Speedometer shows it).
var measured_speed := 0.0
var body: CharacterBody3D
## The grid movement rules that move the body (in place of move_and_slide).
var grid := GridBody.new()
## Held keys: the real keyboard, or a replay's script (PlayerKeys).
var keys := PlayerKeys.new()
## Off in replays (ReplayDriver): the GPU simulator has no bunny-hop chain.
var bhop_enabled := true
var camera: Camera3D
var hud: CanvasLayer

## The slide from the shop (SlideMove).
var slide := SlideMove.new()
var assist := JumpAssist.new()  # goes off with bhop_enabled, so replays stay exact

var bhop_count := 0
var time_on_ground := 0.0
var prev_h_speed := 0.0
var knockback_timer := 0.0
## The speed an impulse grenade gave, kept in the air and through hops.
var momentum := AirMomentum.new()
## Running along the arena's walls.
var wall := WallRun.new()
## Where a fall ends: back where it stood, or at its spawn.
var walk_off := WalkOff.new()
var speed_fov: SpeedFov
## True from a knockback until the player lands again: the HUD shows a red
## vignette (KnockbackVignette), and after a bat hit the FOV holds still.
var knocked_back := false
## The last push was a bat hit, and it ended the hop streak.
var _bat_push := false
var _streak_broken := false
## Grid cell of a build the player slammed into (hit side-on or from below,
## not landed on) during the current knockback; player.gd reports it to the
## server and clears it. Only the first slam of each knockback is kept.
var slam_cell: Variant = null
var _slam_seen := false

## The direction the movement keys held on the last tick (unit length or zero).
var held_direction := Vector3.ZERO

var is_drifting := false
var drift_dir := Vector3.ZERO  # the direction actually used for movement while drifting
var drift_zoom_t := 0.0  # time spent drifting, drives the speed-line zoom


func _init(p_body: CharacterBody3D, p_camera: Camera3D, p_hud: CanvasLayer) -> void:
	body = p_body
	camera = p_camera
	hud = p_hud
	speed_fov = SpeedFov.new(camera)
	grid.walls = wall.walls


func physics_step(delta: float) -> void:
	if respawn_left > 0.0:
		respawn_left -= delta
		body.velocity = Vector3.ZERO
		measured_speed = 0.0
		return
	var basis := body.global_transform.basis

	# 1. Input
	var direction := Vector3.ZERO
	if keys.key(KEY_W):
		direction -= basis.z
	elif keys.key(KEY_S):
		direction += basis.z
	if keys.key(KEY_A):
		direction -= basis.x
	elif keys.key(KEY_D):
		direction += basis.x
	var move_dir := direction.normalized()
	held_direction = move_dir

	# 1b. Bunny-hop tracking. Any break in the chain resets it.
	var holding_movt_key := move_dir != Vector3.ZERO or (DRIFT_ENABLED and keys.key(KEY_SHIFT))
	var h_speed := Vector2(body.velocity.x, body.velocity.z).length()
	time_on_ground = time_on_ground + delta if grid.on_floor else 0.0
	var jump_down := keys.action("ui_accept")
	var chain_time := time_on_ground if holding_movt_key else INF
	var pushed := knocked_back or momentum.active
	var early := bhop_enabled and assist.tick(delta, jump_down, grid, body.global_position, chain_time, pushed)
	if (
		not holding_movt_key
		or (grid.on_floor and not keys.key(KEY_SPACE) and not early)
		or (bhop_count > 0 and h_speed < prev_h_speed - 0.001)
		or _streak_broken
	):
		bhop_count = 0
	_streak_broken = false

	# 1c. Drift (Shift held; stays active while Shift is held even with no keys).
	var drifting_this_frame := (
		DRIFT_ENABLED
		and keys.key(KEY_SHIFT)
		and (move_dir != Vector3.ZERO or (is_drifting and drift_dir != Vector3.ZERO))
	)
	# Leaving a drift kills the bhop chain so drift speed doesn't carry over.
	if is_drifting and not drifting_this_frame:
		bhop_count = 0
	is_drifting = drifting_this_frame

	var effective_move_dir: Vector3
	if is_drifting:
		if move_dir != Vector3.ZERO:
			var turned := drift_dir.lerp(move_dir, DRIFT_TURN_RATE * delta).normalized()
			drift_dir = move_dir if drift_dir == Vector3.ZERO else turned
		effective_move_dir = drift_dir
	else:
		drift_dir = move_dir
		effective_move_dir = move_dir

	# 2. Sliding
	if slide.tick(delta, keys.key(SlideMove.KEY), grid.on_floor, move_dir):
		momentum.stop()  # or the slide's speed would be kept in the air
		body.velocity.x = slide.direction.x * SlideMove.SPEED
		body.velocity.z = slide.direction.z * SlideMove.SPEED
		slid.emit(slide.direction)

	var boost_per_hop := BHOP_DRIFT_BOOST_PER_HOP if is_drifting else BHOP_BOOST_PER_HOP
	var current_speed := SPEED + bhop_count * boost_per_hop
	var target_vel_x := effective_move_dir.x * current_speed
	var target_vel_z := effective_move_dir.z * current_speed
	var weight := 10.0 * delta if is_drifting else AIR_CONTROL * delta

	if slide.active:
		target_vel_x = slide.direction.x * SlideMove.SPEED
		target_vel_z = slide.direction.z * SlideMove.SPEED
		weight = 8.0 * delta
	elif grid.on_floor:
		weight = 10.0 * delta if is_drifting else GROUND_CONTROL * delta

	if knockback_timer > 0.0:
		knockback_timer -= delta
		weight *= KNOCKBACK_CONTROL
	weight *= wall.control()
	var on_wall := _ride_wall(delta, move_dir, jump_down)

	# 3. Velocity, jump, gravity
	if momentum.active:
		momentum.check_end(h_speed, current_speed, time_on_ground)
	if on_wall:
		body.velocity = wall.velocity
	elif momentum.active:
		var wish := Vector2(effective_move_dir.x, effective_move_dir.z)
		# As with any push, the keys barely count at first, so holding W doesn't eat it.
		var control := KNOCKBACK_CONTROL if knockback_timer > 0.0 else 1.0
		var kept := momentum.steer(Vector2(body.velocity.x, body.velocity.z), wish, delta * control)
		body.velocity.x = kept.x
		body.velocity.z = kept.y
	else:
		body.velocity.x = lerp(body.velocity.x, target_vel_x, weight)
		body.velocity.z = lerp(body.velocity.z, target_vel_z, weight)

	var registry := BuildWorld.of(body.get_tree()).registry
	var late := not on_wall and bhop_enabled and assist.is_late_jump(grid, registry, body.global_position)
	if late or ((jump_down or early) and grid.on_floor):
		var ground_time := assist.edge_ground_time if late else time_on_ground
		# A bhop only counts when jumping right after landing (before the edge, if late).
		var quick := bhop_enabled and holding_movt_key and ground_time <= BHOP_GROUND_WINDOW
		bhop_count = mini(bhop_count + 1, BHOP_MAX_HOPS) if quick else 0
		# A blast's lift must not shrink to a jump.
		body.velocity.y = assist.late_velocity(delta) if late else maxf(body.velocity.y, JUMP_VELOCITY)
		assist.on_jump()
		time_on_ground = 0.0
		slide.stop()
		jumped.emit()

	if not grid.on_floor and not on_wall:
		body.velocity.y -= GRAVITY * delta

	prev_h_speed = Vector2(body.velocity.x, body.velocity.z).length()
	var before := body.global_position
	grid.pos = before
	grid.vel = body.velocity
	var was_in_air := not grid.on_floor
	grid.step(registry, delta)
	body.global_position = grid.pos
	var fall := body.velocity.y  # landing zeroes it
	body.velocity = grid.vel
	measured_speed = Vector2(grid.pos.x - before.x, grid.pos.z - before.z).length() / delta
	if was_in_air and grid.on_floor:
		landed.emit(maxf(-fall, 0.0))

	# A slam is touching a piece anywhere but its walkable top: a wall or an
	# underside. Only the first of each knockback is kept.
	if knocked_back and not _slam_seen and grid.hit_cell != null:
		slam_cell = grid.hit_cell
		_slam_seen = true
	if knocked_back and knockback_timer <= 0.0 and (grid.on_floor or momentum.active):
		knocked_back = false

	if grid.on_floor:
		walk_off.stood(grid.ground_cell, knockback_timer <= 0.0)
	elif has_fallen():
		var back := walk_off.way_back(registry)
		if back != WalkOff.NOWHERE:
			_stand_still_at(back + Vector3.UP * WalkOff.RETURN_HEIGHT)

	_update_speed_feedback(delta, h_speed)


# True when a wall decides this tick's velocity: held by it, or jumping off it.
func _ride_wall(delta: float, move_dir: Vector3, jump_down: bool) -> bool:
	if grid.on_floor:
		wall.land()
	var free := not grid.on_floor and knockback_timer <= 0.0
	var look := -body.global_transform.basis.z
	var run := keys.key(KEY_W)
	if not wall.tick(delta, body.global_position, body.velocity, look, move_dir, run, jump_down, free):
		return false
	momentum.stop()
	knocked_back = false
	bhop_count = 0
	if wall.jumped:
		assist.on_jump()
		jumped.emit()
	return true


## True when the body stood on a piece after its last physics step.
func on_floor() -> bool:
	return grid.on_floor


## Called when a knockback lands on this player (see player.gd receive_knockback_rpc).
func start_knockback() -> void:
	knockback_timer = KNOCKBACK_TIME
	knocked_back = true
	walk_off.pushed()
	_slam_seen = false
	slide.stop()
	_bat_push = true
	_streak_broken = true
	momentum.stop()  # a bat hit; an impulse starts it again right after (keep_momentum)


## The push that just landed came from an impulse grenade: its speed is kept
## until the player walks on the ground again (AirMomentum). One's own grenade
## `underfoot` sends a running player on the way they run: a few centimetres
## either side of the feet mustn't decide between a boost and a dead stop.
func keep_momentum(underfoot := false) -> void:
	_bat_push = false
	_streak_broken = false
	var push := Vector2(body.velocity.x, body.velocity.z)
	if underfoot and held_direction != Vector3.ZERO:
		push = Vector2(held_direction.x, held_direction.z) * AirMomentum.MAX_SPEED
	var flight := momentum.start(push)
	body.velocity.x = flight.x
	body.velocity.z = flight.y
	time_on_ground = 0.0


## True below the arena: an enemy sent it off (who walks off is back before this is asked).
## The player keeps falling until the server answers its fall report with a respawn
## (player.gd report_fell).
func has_fallen() -> bool:
	return body.global_position.y < RESPAWN_Y


## Back to the spawn point, standing still (fell off, or killed).
func respawn(spawn: Vector3, yaw: float) -> void:
	respawn_left = 0.0
	body.rotation.y = yaw
	slide.reset()
	walk_off.reset(spawn + Vector3.DOWN * SeedLayout.SPAWN_HEIGHT)
	_stand_still_at(spawn)
	respawned.emit()


func _stand_still_at(at: Vector3) -> void:
	body.global_position = at
	body.velocity = Vector3.ZERO
	grid.on_floor = false
	assist.reset()
	wall.reset()
	knocked_back = false
	knockback_timer = 0.0
	momentum.stop()


# FOV widens with horizontal speed (but not from a bat hit's push; an impulse's
# counts from the start, or it would kick in mid-flight); speed lines zoom while drifting.
func _update_speed_feedback(delta: float, h_speed: float) -> void:
	if knocked_back and _bat_push:
		speed_fov.hold()
	else:
		speed_fov.update(h_speed, delta)
	var streak := hud.get_node_or_null("SpeedLines") as Control
	if not streak:
		return
	if is_drifting:
		drift_zoom_t += delta
		# Asymptotic curve from 1.0 toward 2.5; ~85% of the way after ~8 s.
		var drift_scale := 1.0 + 1.5 * (1.0 - exp(-0.25 * drift_zoom_t))
		streak.pivot_offset = streak.size / 2.0
		streak.scale = Vector2(drift_scale, drift_scale)
		streak.visible = true
	else:
		drift_zoom_t = 0.0
		streak.visible = false
