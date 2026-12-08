class_name BatThrow
extends RefCounted

## Rules for throwing the bat (right mouse held, then released). Pure maths,
## used by the owning peer (charge) and by the server (launch, checks,
## knockback); player.gd does the networking. Never sends RPCs.
##
## Tuning knobs: MAX_CHARGE_TIME, MIN_SPEED, MAX_SPEED, GRAVITY.

## Holding longer than this gives no extra power (seconds).
const MAX_CHARGE_TIME := 1.0
## Launch speed (m/s) for a tap and for a full charge.
const MIN_SPEED := 9.0
const MAX_SPEED := 27.0
## Pull on the bat in flight (m/s²); the same as on players, so arcs read alike.
const GRAVITY := 15.0
## The bat leaves this far in front of the camera, clear of the thrower's face.
const FORWARD_OFFSET := 0.3
## Server: how far (metres) the client's launch point may be from where the
## server sees the thrower's camera. Its copy lags, so this is generous.
const ORIGIN_SLACK := 1.0


## Share of a full charge (0..1) after holding for `hold_time` seconds.
static func charge_fraction(hold_time: float) -> float:
	return clampf(hold_time / MAX_CHARGE_TIME, 0.0, 1.0)


## Launch velocity for a throw toward `direction` with this charge. The
## server calls it, so a client can't pick its own speed.
static func launch_velocity(direction: Vector3, charge: float) -> Vector3:
	var speed := lerpf(MIN_SPEED, MAX_SPEED, clampf(charge, 0.0, 1.0))
	return direction.normalized() * speed


## Server: the client's launch point if it is near the thrower's camera as the
## server sees it, otherwise that camera position.
static func server_origin(claimed: Vector3, server_eye: Vector3) -> Vector3:
	return claimed if claimed.distance_to(server_eye) <= ORIGIN_SLACK else server_eye


## Server: a throw must go roughly the way the thrower faces (same allowance
## as a bat swing). Straight up or down has no horizontal facing: allowed.
static func server_direction_ok(direction: Vector3, thrower_yaw: float) -> bool:
	if not direction.is_finite() or direction.length() < 0.01:
		return false
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length() < 0.01:
		return true
	var forward := Vector3.FORWARD.rotated(Vector3.UP, thrower_yaw)
	return forward.angle_to(flat) <= deg_to_rad(MeleeHitArea.SERVER_MAX_HIT_ANGLE_DEG)


## Knockback from a thrown bat: the way it was flying, lifted like a swing.
static func knockback_for(bat_velocity: Vector3) -> Vector3:
	var away := Vector3(bat_velocity.x, 0.0, bat_velocity.z)
	if away.length() < 0.01:
		away = Vector3.FORWARD
	return (away.normalized() + Vector3.UP * MeleeHitArea.KNOCKBACK_LIFT).normalized() * MeleeHitArea.KNOCKBACK_STRENGTH
