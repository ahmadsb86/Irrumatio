class_name HandClip
extends RefCounted

## A first-person move: key poses in time, joined by one smooth curve through all of
## them, so the hand travels on arcs and its speed never jumps. How close two keys
## stand in time sets how fast the hand goes between them. Plain data.

var length := 0.0
## How much of the move shows a smear behind the bat, from and to these seconds.
var smear_from := 0.0
var smear_to := 0.0
var _times: Array[float] = []
var _poses: Array[HandPose] = []


func key(time: float, pose: HandPose) -> HandClip:
	_times.append(time)
	_poses.append(pose)
	length = time
	return self


func smear(from: float, to: float) -> HandClip:
	smear_from = from
	smear_to = to
	return self


func at(time: float) -> HandPose:
	var last := _times.size() - 1
	if time <= _times[0]:
		return _poses[0]
	if time >= _times[last]:
		return _poses[last]
	var i := 0
	while _times[i + 1] < time:
		i += 1
	var a := _poses[i]
	var b := _poses[i + 1]
	var before := _poses[maxi(i - 1, 0)]
	var after := _poses[mini(i + 2, last)]
	var span := _times[i + 1] - _times[i]
	var share := (time - _times[i]) / span
	# Times are counted from key a. The ends repeat their own pose one span further out.
	var pre := (_times[i - 1] - _times[i]) if i > 0 else -span
	var post := (_times[i + 2] - _times[i]) if i + 2 <= last else span * 2.0
	var pose := HandPose.new()
	pose.at = a.at.cubic_interpolate_in_time(b.at, before.at, after.at, share, span, pre, post)
	pose.turn = (
		a.turn.spherical_cubic_interpolate_in_time(b.turn, before.turn, after.turn, share, span, pre, post).normalized()
	)
	pose.stiff = lerpf(a.stiff, b.stiff, share)
	return pose
