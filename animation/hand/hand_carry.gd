class_name HandCarry
extends RefCounted

## What is left of the hand's last move when the next one starts: the gap between the
## two, closing on springs, so any move can cut into any other without a jump.

var _at := AnimSpring.new(1.0)
var _turn := AnimSpring.new(1.0)
var _flick := AnimSpring.new(1.0)
## The same as last frame, for the smear drawn between the two.
var _was_at := Vector3.ZERO
var _was_turn := Vector3.ZERO
var _was_flick := Vector3.ZERO


## From the hand as it is (`out`, moving at `speed`, `spin`) to a move that begins at
## `raw` and is at `soon` `step` seconds later. `fade`: how fast the gap closes.
func start(
	out: HandPose, speed: Vector3, spin: Vector3, raw: HandPose, soon: HandPose, step: float, fade: float
) -> void:
	_at.speed = fade
	_turn.speed = fade
	_flick.speed = fade
	_at.value = out.at - raw.at
	_turn.value = turn_between(raw.turn, out.turn)
	_flick.value = turn_between(raw.flick, out.flick)
	_flick.velocity = Vector3.ZERO
	_at.velocity = speed - (soon.at - raw.at) / step
	_turn.velocity = spin - turn_between(raw.turn, soon.turn) / step
	drawn()


## Into a swing only the place is carried: old speed would bend its path.
func stand_still() -> void:
	_at.velocity = Vector3.ZERO
	_turn.velocity = Vector3.ZERO


func tick(delta: float) -> void:
	_at.tick(Vector3.ZERO, delta)
	_turn.tick(Vector3.ZERO, delta)
	_flick.tick(Vector3.ZERO, delta)


## The frame is drawn: what is left now is last frame's from here on.
func drawn() -> void:
	_was_at = _at.value
	_was_turn = _turn.value
	_was_flick = _flick.value


## `raw` with the leftovers on it. `ago` 0..1: how far back toward last frame's.
func onto(raw: HandPose, ago := 0.0) -> HandPose:
	var pose := HandPose.new()
	pose.at = raw.at + _at.value.lerp(_was_at, ago)
	pose.turn = (HandSway._turn(_turn.value.lerp(_was_turn, ago)) * raw.turn).normalized()
	pose._copy_grip(raw, raw, 0.0)
	pose.flick = (HandSway._turn(_flick.value.lerp(_was_flick, ago)) * raw.flick).normalized()
	return pose


## The turn from `a` to `b` the short way, as an axis scaled by its angle.
static func turn_between(a: Quaternion, b: Quaternion) -> Vector3:
	var turn := (b * a.inverse()).normalized()
	if turn.w < 0.0:
		turn = -turn
	var angle := turn.get_angle()
	return turn.get_axis() * angle if angle > 0.00001 else Vector3.ZERO
