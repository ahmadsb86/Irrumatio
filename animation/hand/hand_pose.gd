class_name HandPose
extends RefCounted

## Where the first-person hand is: the grip's place in the view (metres; right, up,
## back) and how what it holds is turned. The held item's long axis is the turn's Y,
## the way the hand reaches from the wrist its X. Plain data.

var at := Vector3.ZERO
var turn := Quaternion.IDENTITY
## 1: shoulder, elbow and wrist are one straight line (a heavy swing). 0: the arm hangs loose.
var stiff := 0.0
## 1: the hand is on top and what it holds hangs under it. 0: it sits in the middle of the hand.
var over := 0.0
## 1: what is held goes on in the arm's own line, its grip in the very middle of the hand, so
## the end of its handle is hidden in the arm.
var in_line := 0.0
## What is held turned further inside the hand, which itself stays as it is: a flick of the
## wrist that never bends the arm.
var flick := Quaternion.IDENTITY


## A pose from the way the held item points and, roughly, the way the hand reaches.
static func make(p_at: Vector3, points: Vector3, reaches: Vector3) -> HandPose:
	var pose := HandPose.new()
	pose.at = p_at
	var y := points.normalized()
	var x := (reaches - y * reaches.dot(y)).normalized()
	pose.turn = Basis(x, y, x.cross(y)).get_rotation_quaternion()
	return pose


static func between(a: HandPose, b: HandPose, share: float) -> HandPose:
	var pose := HandPose.new()
	pose.at = a.at.lerp(b.at, share)
	pose.turn = a.turn.slerp(b.turn, share)
	pose._copy_grip(a, b, share)
	return pose


## Turned by `turning` about `pivot`, then moved by `shift`: how sways carry the
## whole arm along rather than twisting the hand on the spot.
func swung(turning: Quaternion, pivot: Vector3, shift: Vector3) -> HandPose:
	var pose := HandPose.new()
	pose.at = pivot + turning * (at - pivot) + shift
	pose.turn = turning * turn
	pose._copy_grip(self, self, 0.0)
	return pose


## How what is held is turned, flick and all.
func held() -> Quaternion:
	return turn * flick


func _copy_grip(a: HandPose, b: HandPose, share: float) -> void:
	stiff = lerpf(a.stiff, b.stiff, share)
	over = lerpf(a.over, b.over, share)
	in_line = lerpf(a.in_line, b.in_line, share)
	flick = a.flick.slerp(b.flick, share)


func transform() -> Transform3D:
	return Transform3D(Basis(turn), at)
