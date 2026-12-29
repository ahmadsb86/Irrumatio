class_name BodyRig
extends RefCounted

## Draws a BodyPose: turns hips, spine and head as asked, and bends knees and elbows so
## that feet and hands end up exactly where the pose wants them (two-bone IK, solved
## with the law of cosines). Writes the skeleton's bones, nothing else.

const Part := BodyPose.Part
const SIDES: Array[String] = [".l", ".r"]
## A limb never quite straightens: the last few percent would snap.
const REACH := 0.985
## The foot rolls over the ball going up on its toes, and over the heel the other way.
const BALL := Vector3(0.0, 0.0, 0.1)
const HEEL := Vector3(0.0, 0.0, -0.08)
## Between the shoulders, in the rig's rest pose.
const SHOULDERS := Vector3(0.0, 1.107, 0.0)

var skeleton: Skeleton3D
var _bone: Dictionary[String, int] = {}
var _rest: Dictionary[String, Transform3D] = {}
## Where each bone drawn this time is, in the skeleton's frame.
var _now: Array[Transform3D] = []


func _init(p_skeleton: Skeleton3D) -> void:
	skeleton = p_skeleton
	for i in skeleton.get_bone_count():
		_bone[skeleton.get_bone_name(i)] = i
		_rest[skeleton.get_bone_name(i)] = skeleton.get_bone_global_rest(i)
	_now.resize(skeleton.get_bone_count())


func draw(pose: BodyPose) -> void:
	var p := pose.parts
	_now[_bone["root"]] = Transform3D.IDENTITY
	var hips := Basis.from_euler(p[Part.HIPS_TURN])
	_put("hips", Transform3D(hips, _rest["hips"].origin + p[Part.HIPS]))
	_put("spine", _follow("hips", "spine", hips * Basis.from_euler(p[Part.SPINE_TURN])))
	var chest_turn := _now[_bone["spine"]].basis * Basis.from_euler(p[Part.CHEST_TURN])
	_put("chest", _follow("spine", "chest", chest_turn))
	_put("head", _follow("chest", "head", Basis.from_euler(p[Part.HEAD_TURN])))
	for side in 2:
		_draw_leg(SIDES[side], p[Part.FOOT_L + side], p[Part.SOLE_L + side], p[Part.HIPS_TURN].y)
		_draw_arm(SIDES[side], Part.HAND_L if side == 0 else Part.HAND_R, p)


func _draw_leg(side: String, at: Vector3, sole: Vector3, hips_yaw: float) -> void:
	var turned := Basis.from_euler(sole)
	var flat := Basis.from_euler(Vector3(0.0, sole.y, 0.0))
	var pivot := BALL if sole.x > 0.0 else HEEL
	var ankle_rest := _rest["foot" + side].origin
	ankle_rest.x = 0.0
	var ankle := at + flat * pivot + turned * (ankle_rest - pivot)
	var hip := _now[_bone["hips"]] * (_rest["upperleg" + side].origin - _rest["hips"].origin)
	var knee_way := Basis(Vector3.UP, lerp_angle(hips_yaw, sole.y, 0.5)) * Vector3(0.0, 0.25, 1.0)
	ankle = _limb("upperleg" + side, "lowerleg" + side, "foot" + side, hip, ankle, knee_way, Vector3.BACK)
	_put("foot" + side, Transform3D(turned * _rest["foot" + side].basis, ankle))
	# Up on its toes, the toes themselves stay flat on the ground.
	var toes := flat if sole.x > 0.0 else turned
	var toes_at := _now[_bone["foot" + side]] * (_rest["foot" + side].affine_inverse() * _rest["toes" + side].origin)
	_put("toes" + side, Transform3D(toes * _rest["toes" + side].basis, toes_at))


func _draw_arm(side: String, first: int, p: PackedVector3Array) -> void:
	var chest := _now[_bone["chest"]] * _rest["chest"].affine_inverse()
	var slot_rest := _rest["handslot" + side]
	var out_rest := Vector3.RIGHT if side == ".l" else Vector3.LEFT
	var turn := _frame(p[first + 1], p[first + 2]) * _frame(Vector3.BACK, out_rest).inverse()
	var hand := chest.basis * turn
	var grip := chest * (SHOULDERS + p[first])
	var wrist := grip + hand * (_rest["wrist" + side].origin - slot_rest.origin)
	var shoulder := chest * _rest["upperarm" + side].origin
	var elbow_way := chest.basis * p[first + 3]
	wrist = _limb("upperarm" + side, "lowerarm" + side, "wrist" + side, shoulder, wrist, elbow_way, Vector3.FORWARD)
	for bone: String in ["wrist", "hand", "handslot"]:
		var rest := _rest[bone + side]
		var at := wrist + hand * (rest.origin - _rest["wrist" + side].origin)
		_put(bone + side, Transform3D(hand * rest.basis, at))


# Bends a limb from `from` toward `to`, its joint toward `way`. Returns where it ends.
# `rest_way` is the way the joint points at rest.
func _limb(
	upper: String, lower: String, tip: String, from: Vector3, to: Vector3, way: Vector3, rest_way: Vector3
) -> Vector3:
	var top := _rest[upper].origin
	var joint_rest := _rest[lower].origin
	var end := _rest[tip].origin
	var a := top.distance_to(joint_rest)
	var b := joint_rest.distance_to(end)
	var along := to - from
	var far := clampf(along.length(), absf(a - b) * 1.05 + 0.001, (a + b) * REACH)
	along = along.normalized() if along.length() > 0.0001 else Vector3.DOWN
	var bend := acos(clampf((a * a + far * far - b * b) / (2.0 * a * far), -1.0, 1.0))
	var side := (way - along * way.dot(along)).normalized()
	var joint := from + (along * cos(bend) + side * sin(bend)) * a
	to = from + along * far
	var upper_turn := _frame(joint - from, side) * _frame(joint_rest - top, rest_way).inverse()
	var lower_turn := _frame(to - joint, side) * _frame(end - joint_rest, rest_way).inverse()
	_put(upper, Transform3D(upper_turn * _rest[upper].basis, from))
	_put(lower, Transform3D(lower_turn * _rest[lower].basis, joint))
	return to


# Where `bone` lands when its parent moved, facing `turn`.
func _follow(parent: String, bone: String, turn: Basis) -> Transform3D:
	var at := _now[_bone[parent]] * (_rest[parent].affine_inverse() * _rest[bone].origin)
	return Transform3D(turn, at)


func _put(bone: String, place: Transform3D) -> void:
	var i := _bone[bone]
	_now[i] = place
	var local := _now[skeleton.get_bone_parent(i)].affine_inverse() * place
	skeleton.set_bone_pose_position(i, local.origin)
	skeleton.set_bone_pose_rotation(i, local.basis.get_rotation_quaternion())


# Axes with Y along `along` and Z as near `beside` as they allow.
static func _frame(along: Vector3, beside: Vector3) -> Basis:
	var y := along.normalized()
	var x := y.cross(beside)
	x = x.normalized() if x.length() > 0.0001 else y.cross(Vector3(0.31, 0.27, 0.91)).normalized()
	return Basis(x, y, x.cross(y))
