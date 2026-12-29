class_name BodyClip
extends RefCounted

## A move of the third-person body's upper half: key poses in time on one smooth curve.
## The arms are taken over whole; the torso's twist and the hips' shift go on top of
## whatever the body is doing, so a swing works standing, running or in the air.
## Plain data.

const PART := BodyPose.Part
## What a key holds, in this order: twist, shift, then both hands as in BodyPose.
const TWIST := 0
const SHIFT := 1
const HANDS := 2
const HAND_PARTS := 8
## How the twist is shared out along the back.
const HIPS_SHARE := 0.2
const SPINE_SHARE := 0.35
const CHEST_SHARE := 0.45

var length := 0.0
## Seconds over which the arms go back to the body's own swing at the end.
var give_back := 0.16
## The bat leaves a smear between these.
var smear_from := 0.0
var smear_to := 0.0
var _times: Array[float] = []
var _keys: Array[PackedVector3Array] = []


## A key pose. `right` and `left` are each [at, points, reaches, elbow], given as seen
## from the figure, facing ahead, however far the twist turns the chest under them.
func key(time: float, twist: Vector3, shift: Vector3, right: Array[Vector3], left: Array[Vector3]) -> BodyClip:
	var all := PackedVector3Array([twist, shift])
	var untwist := Basis.from_euler(twist).inverse()
	for hand: Array[Vector3] in [left, right]:
		all.append(untwist * hand[0])
		for i in range(1, 4):
			all.append((untwist * hand[i]).normalized())
	_times.append(time)
	_keys.append(all)
	length = time
	return self


func smear(from: float, to: float) -> BodyClip:
	smear_from = from
	smear_to = to
	return self


## Lays the move, `time` seconds in, over `pose`.
func lay_over(pose: BodyPose, time: float) -> void:
	var now := _at(time)
	var weight := smoothstep(0.0, 1.0, clampf((length - time) / give_back, 0.0, 1.0))
	for i in HAND_PARTS:
		pose.parts[PART.HAND_L + i] = pose.parts[PART.HAND_L + i].lerp(now[HANDS + i], weight)
	pose.parts[PART.HIPS_TURN] += now[TWIST] * HIPS_SHARE * weight
	pose.parts[PART.SPINE_TURN] += now[TWIST] * SPINE_SHARE * weight
	pose.parts[PART.CHEST_TURN] += now[TWIST] * CHEST_SHARE * weight
	pose.parts[PART.HIPS] += now[SHIFT] * weight


func _at(time: float) -> PackedVector3Array:
	var last := _times.size() - 1
	if time <= _times[0]:
		return _keys[0]
	if time >= _times[last]:
		return _keys[last]
	var i := 0
	while _times[i + 1] < time:
		i += 1
	var span := _times[i + 1] - _times[i]
	var share := (time - _times[i]) / span
	var pre := (_times[i - 1] - _times[i]) if i > 0 else -span
	var post := (_times[i + 2] - _times[i]) if i + 2 <= last else span * 2.0
	var before := _keys[maxi(i - 1, 0)]
	var after := _keys[mini(i + 2, last)]
	var out := PackedVector3Array()
	out.resize(_keys[i].size())
	for part in out.size():
		out[part] = _keys[i][part].cubic_interpolate_in_time(
			_keys[i + 1][part], before[part], after[part], share, span, pre, post
		)
	return out
