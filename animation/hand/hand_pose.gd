class_name HandPose
extends RefCounted

## Where the first-person hand is: the grip's place in the view (metres; right, up,
## back) and how what it holds is turned. The held item's long axis is the turn's Y,
## the way the hand reaches from the wrist its X. Plain data.

var at := Vector3.ZERO
var turn := Quaternion.IDENTITY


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
	return pose


## Turned by `turning` about `pivot`, then moved by `shift`: how sways carry the
## whole arm along rather than twisting the hand on the spot.
func swung(turning: Quaternion, pivot: Vector3, shift: Vector3) -> HandPose:
	var pose := HandPose.new()
	pose.at = pivot + turning * (at - pivot) + shift
	pose.turn = turning * turn
	return pose


func transform() -> Transform3D:
	return Transform3D(Basis(turn), at)
