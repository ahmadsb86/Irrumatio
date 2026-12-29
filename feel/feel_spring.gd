class_name FeelSpring
extends RefCounted

## A knock that dies away: kicked to a size, it is there within a few hundredths of a
## second and settles back to nothing without swinging past it. Solved exactly, so it
## looks the same at any frame rate. A kick can also stick at its height for a moment:
## the hit stop, which is only ever in the picture, never in the game. Pure maths.

## Below this it counts as still, so nothing creeps on for ever.
const STILL := 0.00001

var value := Vector3.ZERO
var _speed := Vector3.ZERO
var _rate: float
## Seconds until the spring sticks, and how long it then does.
var _stick_in := 0.0
var _stick_left := 0.0


## `peak_time`: seconds from a kick to its height.
func _init(peak_time: float) -> void:
	_rate = 1.0 / peak_time


## Adds a knock that is `peak` at its height, and sticks there for `stick` seconds.
func kick(peak: Vector3, stick := 0.0) -> void:
	_speed += peak * _rate * exp(1.0)
	if stick > 0.0:
		_stick_in = 1.0 / _rate
		_stick_left = stick


func tick(delta: float) -> void:
	var left := delta
	if _stick_left > 0.0:
		var before := minf(left, _stick_in)
		_move(before)
		_stick_in -= before
		left -= before
		if _stick_in > 0.0:
			return
		var stuck := minf(left, _stick_left)
		_stick_left -= stuck
		left -= stuck
	_move(left)


func stop() -> void:
	value = Vector3.ZERO
	_speed = Vector3.ZERO
	_stick_left = 0.0


func _move(delta: float) -> void:
	if delta <= 0.0:
		return
	var fade := exp(-_rate * delta)
	var step := (_speed + _rate * value) * delta
	value = (value + step) * fade
	_speed = (_speed - _rate * step) * fade
	if value.length_squared() < STILL * STILL and _speed.length_squared() < STILL * STILL:
		value = Vector3.ZERO
		_speed = Vector3.ZERO
