class_name BodyCarry
extends RefCounted

## Keeps a body from ever jumping: when its pose is suddenly made of other things, what
## was seen last is carried over and fades out of the new one. Visual only.

const PART := BodyPose.Part
## Feet find the ground faster than the rest settles.
const FADE_FEET := 1.6
const NOTHING := 0.002

## The pose drawn last.
var last := BodyPose.new()
var _left := PackedVector3Array()
var _time := 0.0
var _fade := 0.0
var _jumped := false
var _jumped_feet := false


func _init() -> void:
	_left.resize(PART.COUNT)


## Nothing from before counts.
func clear() -> void:
	_jumped = false
	_left.fill(Vector3.ZERO)


## From here on the pose is made of other things; `fade` is how fast the old one goes.
func cut(fade: float, feet_too: bool) -> void:
	_jumped = true
	_jumped_feet = _jumped_feet or feet_too
	_fade = fade


## Lays what is left of the old pose over the new one.
func add(pose: BodyPose, delta: float) -> void:
	if _jumped:
		for i in PART.COUNT:
			_left[i] = Vector3.ZERO if _is_foot(i) and not _jumped_feet else last.parts[i] - pose.parts[i]
		_jumped = false
		_jumped_feet = false
		_time = 0.0
	_time += delta
	var left := _left_after(_time * _fade)
	if left >= NOTHING:
		var feet_left := _left_after(_time * _fade * FADE_FEET)
		for i in PART.COUNT:
			pose.parts[i] += _left[i] * (feet_left if _is_foot(i) else left)
	last = pose


static func _is_foot(part: int) -> bool:
	return part >= PART.FOOT_L and part <= PART.SOLE_R


static func _left_after(x: float) -> float:
	return (1.0 + x) * exp(-x)
