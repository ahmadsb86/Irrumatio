class_name HandArm
extends RefCounted

## Draws the first-person arm to wherever the hand is (HandPose): the hand holds the
## grip, the forearm follows the wrist, and the sleeve reaches back to a shoulder that
## stays out of sight, as far as it takes (models/body_skin.gd hangs its two ends on two
## bones). The bones are cut loose from each other so each can be put straight where it
## belongs. Owning peer only.

const UPPER := "upperarm.r"
const FORE := "lowerarm.r"
const HAND := "hand.r"
const SLOT := "handslot.r"
## Carries the shoulder's end of the sleeve.
const ROOT := "chest"
## The rig's size in the view.
const SIZE := 0.3
## Bone lengths and the grip's place in the hand, from the rig (view metres).
const UPPER_LENGTH := 0.2419 * SIZE
const FORE_LENGTH := 0.26 * SIZE
const WRIST_TO_HAND := 0.0738 * SIZE
const HAND_TO_GRIP := Vector3(0.0961, 0.0, -0.0575) * SIZE
## Where the arm comes from: past the lower right corner.
const SHOULDER := Vector3(0.36, -0.42, -0.14)
## How much the forearm goes on in the hand's own line instead of toward the shoulder.
const WRIST_STIFFNESS := 0.45
## A wrist bends no further than this (radians); past it the elbow comes round instead.
const WRIST_MOST := 0.42
## Hand and arm together bend no further than this (radians).
const ARM_MOST := 1.05
## The arm comes up at least this much for each step to the side.
const STEEP_LEAST := 0.75
## A stiff arm's shoulder comes this much of the way along when the hand crosses the view:
## the body turns with the swing, so the arm hardly has to grow.
const SHOULDER_FOLLOWS := 0.55
const HAND_REST_X := 0.3
## From the wrist to the middle of the round hand, and how far a hand on top is above its grip.
const WRIST_TO_MIDDLE := 0.045
const HAND_OVER := 0.024
## The middle of the hand and the way the arm runs, in the forearm bone's frame: the modelled
## arm (models/player_arm.res) lies beside its bone.
const HAND_MIDDLE := Vector3(0.065, 0.4, -0.057)
## In line, the hand holds the bat this much further up, which hides all of its handle.
const GRIP_DEEP := 0.03
const ARM_LINE := Vector3(0.051, 1.0, 0.0)

var _skeleton: Skeleton3D
var _bones: Dictionary[String, int] = {}
## From the sleeve's own frame to the one ROOT was modelled in.
var _root_offset: Transform3D


func _init(skeleton: Skeleton3D) -> void:
	_skeleton = skeleton
	for bone_name: String in [UPPER, FORE, HAND, SLOT, ROOT]:
		_bones[bone_name] = skeleton.find_bone(bone_name)
		skeleton.set_bone_parent(_bones[bone_name], -1)
	var skin := (skeleton.get_node("Dummy_ArmRight") as MeshInstance3D).skin
	_root_offset = skin.get_bind_pose(_bones[UPPER]) * skin.get_bind_pose(_bones[ROOT]).affine_inverse()


func draw(pose: HandPose) -> void:
	var camera := _skeleton.get_viewport().get_camera_3d()
	if camera == null:
		return
	var grip := Basis(pose.turn)
	var hand_at := pose.at - grip * HAND_TO_GRIP
	var wrist := hand_at - grip.x * WRIST_TO_HAND
	var from_shoulder := wrist - SHOULDER
	var turned := from_shoulder.angle_to(grip.x)
	if turned > ARM_MOST:
		# The elbow goes out to the side, unseen, so the sleeve in view needn't fold.
		from_shoulder = from_shoulder.normalized().slerp(grip.x, 1.0 - ARM_MOST / turned) * from_shoulder.length()
	# Always up from the lower right: level, the sleeve would cut across the view.
	from_shoulder.y = maxf(from_shoulder.y, absf(from_shoulder.x) * STEEP_LEAST)
	var shoulder := wrist - from_shoulder
	var along := (from_shoulder.normalized() * (1.0 - WRIST_STIFFNESS) + grip.x * WRIST_STIFFNESS).normalized()
	var bend := along.angle_to(grip.x)
	if bend > WRIST_MOST:
		along = grip.x.slerp(along, WRIST_MOST / bend)
	if pose.stiff > 0.0:
		var root_at := stiff_shoulder(pose.at)
		shoulder = shoulder.lerp(root_at, pose.stiff)
		var middle := pose.at + Vector3.UP * HAND_OVER * pose.over
		var straight := (middle - root_at).normalized()
		along = along.slerp(straight, pose.stiff)
		wrist = wrist.lerp(middle - straight * WRIST_TO_MIDDLE, pose.stiff)
	var elbow := wrist - along * FORE_LENGTH
	var fore := _limb(along, grip.z)
	if pose.in_line > 0.0:
		var onto := Quaternion((fore * ARM_LINE).normalized(), grip.y)
		fore = Basis(Quaternion.IDENTITY.slerp(onto, pose.in_line)) * fore
		elbow = elbow.lerp(pose.at + grip.y * GRIP_DEEP - fore * HAND_MIDDLE, pose.in_line)
	var sleeve := _limb((elbow - shoulder).normalized(), grip.z)
	var to_skeleton := _skeleton.global_transform.affine_inverse() * camera.global_transform
	# The hand bone's own axes: along the hand is Y, the grip's -Y is its X.
	_put(HAND, to_skeleton, Basis(-grip.y, grip.x, grip.z).scaled(Vector3.ONE * SIZE), hand_at)
	_put(SLOT, to_skeleton, Basis(pose.held()).scaled(Vector3.ONE * SIZE), pose.at)
	_put(FORE, to_skeleton, fore, elbow)
	_put(UPPER, to_skeleton, sleeve, elbow - sleeve.y * UPPER_LENGTH / SIZE)
	var root := Transform3D(sleeve, shoulder) * _root_offset
	_put(ROOT, to_skeleton, root.basis, root.origin)


## Where a stiff arm comes from while the hand is at `at`.
static func stiff_shoulder(at: Vector3) -> Vector3:
	return SHOULDER + Vector3.RIGHT * (at.x - HAND_REST_X) * SHOULDER_FOLLOWS


# A limb's axes: Y along it, rolled with the hand.
func _limb(along: Vector3, roll: Vector3) -> Basis:
	var x := along.cross(roll)
	x = x.normalized() if x.length() > 0.01 else along.cross(Vector3.UP).normalized()
	return Basis(x * SIZE, along * SIZE, x.cross(along) * SIZE)


func _put(bone_name: String, to_skeleton: Transform3D, axes: Basis, at: Vector3) -> void:
	_skeleton.set_bone_pose(_bones[bone_name], to_skeleton * Transform3D(axes, at))
