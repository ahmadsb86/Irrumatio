class_name PlayerMovement
extends RefCounted

## Local movement for the player this peer controls: walking, sliding,
## bunny-hopping, drifting, jump, gravity, respawn and the speed FOV effect.
## Runs only on the owning peer (called from player.gd's authority branch).
## It never touches networking; player.gd copies the result into the sync vars.

## Emitted after respawn() puts the player back at spawn (owning peer).
signal respawned

const GRAVITY := 15.0
const SPEED := 2.8
const SLIDE_SPEED := 10.0
const JUMP_VELOCITY := 4.0
const SLIDE_MAX_TIME := 0.5
const RESPAWN_Y := -10.0
## Temporarily off: the crouch slide (Ctrl) and the shift drift.
const SLIDE_ENABLED := false
const DRIFT_ENABLED := false

# Bunny-hop
const BHOP_BOOST_PER_HOP := 0.08  # extra speed per consecutive hop (normal)
const BHOP_DRIFT_BOOST_PER_HOP := 0.25  # extra speed per consecutive hop (drifting)
const BHOP_MAX_HOPS := 10  # cap so speed can't grow forever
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

var is_sliding := false
var slide_timer := 0.0
var slide_vector := Vector3.ZERO

var bhop_count := 0
var time_on_ground := 0.0
var prev_h_speed := 0.0
var knockback_timer := 0.0
## The speed an impulse grenade gave, kept in the air and through hops.
var momentum := AirMomentum.new()
var speed_fov: SpeedFov
## True from a knockback until the player lands again: the HUD shows a red
## vignette (KnockbackVignette), and after a bat hit the FOV holds still.
var knocked_back := false
## The last push was a bat hit, and it broke off a flight (streak included).
var _bat_push := false
var _flight_broken := false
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
	var holding_movt_key := (
		keys.key(KEY_W)
		or keys.key(KEY_S)
		or keys.key(KEY_A)
		or keys.key(KEY_D)
		or (DRIFT_ENABLED and keys.key(KEY_SHIFT))
	)
	var h_speed := Vector2(body.velocity.x, body.velocity.z).length()
	if (
		not holding_movt_key
		or (grid.on_floor and not keys.key(KEY_SPACE))
		or (bhop_count > 0 and h_speed < prev_h_speed - 0.001)
		or _flight_broken
	):
		bhop_count = 0
	_flight_broken = false
	if grid.on_floor:
		time_on_ground += delta
	else:
		time_on_ground = 0.0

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
			if drift_dir == Vector3.ZERO:
				drift_dir = move_dir
			else:
				drift_dir = drift_dir.lerp(move_dir, DRIFT_TURN_RATE * delta).normalized()
		effective_move_dir = drift_dir
	else:
		drift_dir = move_dir
		effective_move_dir = move_dir

	# 2. Sliding
	if SLIDE_ENABLED and keys.key(KEY_CTRL) and grid.on_floor and not is_sliding and move_dir != Vector3.ZERO:
		is_sliding = true
		slide_timer = SLIDE_MAX_TIME
		slide_vector = move_dir
		body.velocity.x = slide_vector.x * SLIDE_SPEED
		body.velocity.z = slide_vector.z * SLIDE_SPEED

	var boost_per_hop := BHOP_DRIFT_BOOST_PER_HOP if is_drifting else BHOP_BOOST_PER_HOP
	var current_speed := SPEED + bhop_count * boost_per_hop
	var target_vel_x := effective_move_dir.x * current_speed
	var target_vel_z := effective_move_dir.z * current_speed
	var weight := 10.0 * delta if is_drifting else 25.0 * delta

	if is_sliding:
		slide_timer -= delta
		target_vel_x = slide_vector.x * SLIDE_SPEED
		target_vel_z = slide_vector.z * SLIDE_SPEED
		weight = 8.0 * delta
		if slide_timer <= 0 or not grid.on_floor:
			is_sliding = false
	elif grid.on_floor:
		weight = 10.0 * delta if is_drifting else 100.0 * delta

	if knockback_timer > 0.0:
		knockback_timer -= delta
		weight *= KNOCKBACK_CONTROL

	# 3. Velocity, jump, gravity
	if momentum.active:
		momentum.check_end(h_speed, current_speed, time_on_ground)
	if momentum.active:
		var wish := Vector2(effective_move_dir.x, effective_move_dir.z)
		# As with any push, the keys barely count at first, so holding W doesn't eat it.
		var control := KNOCKBACK_CONTROL if knockback_timer > 0.0 else 1.0
		var kept := momentum.steer(Vector2(body.velocity.x, body.velocity.z), wish, delta * control)
		body.velocity.x = kept.x
		body.velocity.z = kept.y
	else:
		body.velocity.x = lerp(body.velocity.x, target_vel_x, weight)
		body.velocity.z = lerp(body.velocity.z, target_vel_z, weight)

	if keys.action("ui_accept") and grid.on_floor:
		# A bhop only counts when jumping right after landing.
		if bhop_enabled and holding_movt_key and time_on_ground <= BHOP_GROUND_WINDOW:
			bhop_count = mini(bhop_count + 1, BHOP_MAX_HOPS)
		else:
			bhop_count = 0
		body.velocity.y = maxf(body.velocity.y, JUMP_VELOCITY)  # a blast's lift must not shrink to a jump
		time_on_ground = 0.0
		is_sliding = false

	if not grid.on_floor:
		body.velocity.y -= GRAVITY * delta

	prev_h_speed = Vector2(body.velocity.x, body.velocity.z).length()
	var before := body.global_position
	grid.pos = before
	grid.vel = body.velocity
	grid.step(BuildWorld.of(body.get_tree()).registry, delta)
	body.global_position = grid.pos
	body.velocity = grid.vel
	var moved := body.global_position - before
	measured_speed = Vector2(moved.x, moved.z).length() / delta

	# A slam is touching a piece anywhere but its walkable top: a wall or an
	# underside. Only the first of each knockback is kept.
	if knocked_back and not _slam_seen and grid.hit_cell != null:
		slam_cell = grid.hit_cell
		_slam_seen = true
	if knocked_back and knockback_timer <= 0.0 and (grid.on_floor or momentum.active):
		knocked_back = false

	_update_speed_feedback(delta, h_speed)


## True when the body stood on a piece after its last physics step.
func on_floor() -> bool:
	return grid.on_floor


## Called when a knockback lands on this player (see player.gd receive_knockback_rpc).
func start_knockback() -> void:
	knockback_timer = KNOCKBACK_TIME
	knocked_back = true
	_slam_seen = false
	is_sliding = false
	_bat_push = true
	_flight_broken = momentum.active
	momentum.stop()  # a bat hit; an impulse starts it again right after (keep_momentum)


## The push that just landed came from an impulse grenade: its speed is kept
## until the player walks on the ground again (AirMomentum). One's own grenade
## `underfoot` sends a running player on the way they run: a few centimetres
## either side of the feet mustn't decide between a boost and a dead stop.
func keep_momentum(underfoot := false) -> void:
	_bat_push = false
	_flight_broken = false
	var push := Vector2(body.velocity.x, body.velocity.z)
	if underfoot and held_direction != Vector3.ZERO:
		push = Vector2(held_direction.x, held_direction.z) * AirMomentum.MAX_SPEED
	var flight := momentum.start(push)
	body.velocity.x = flight.x
	body.velocity.z = flight.y
	time_on_ground = 0.0


## True below the arena. The player keeps falling until the server answers
## its fall report with a respawn (player.gd report_fell).
func has_fallen() -> bool:
	return body.global_position.y < RESPAWN_Y


## Back to the spawn point, standing still (fell off, or killed).
func respawn(spawn: Vector3, yaw: float) -> void:
	respawn_left = 0.0
	body.global_position = spawn
	body.rotation.y = yaw
	body.velocity = Vector3.ZERO
	grid.on_floor = false
	is_sliding = false
	knocked_back = false
	knockback_timer = 0.0
	momentum.stop()
	respawned.emit()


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
