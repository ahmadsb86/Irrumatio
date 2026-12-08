class_name ArmWindup
extends SkeletonModifier3D

## Pulls the first-person arm back over the shoulder while a bat throw
## charges. Runs after the hand's AnimationTree each frame and turns the
## shoulder, elbow and wrist on top of whatever pose it played, by `amount`
## (0 = untouched, 1 = fully drawn back). Each turn is an axis in view space
## (the hand camera's right / up / back), so "back" means back toward the
## player whatever way the bone itself points. Owning peer only; never sends RPCs.

const SHOULDER_BONE := "upperarm.r"
const ELBOW_BONE := "lowerarm.r"
const WRIST_BONE := "wrist.r"
## Turn at full charge for each bone: a view-space axis scaled by the angle
## (radians). Tuned by eye on the viewmodel.
const SHOULDER_TURN := Vector3(1.0, 0.0, 0.0)  # about view right: the hand swings up and back
const ELBOW_TURN := Vector3.ZERO
const WRIST_TURN := Vector3(0.2, 0.0, -0.8)  # the bat leans back past the right shoulder

## 0..1; the arm follows it.
var amount := 0.0


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if skeleton == null or amount <= 0.0:
		return
	_turn(skeleton, SHOULDER_BONE, SHOULDER_TURN)
	_turn(skeleton, ELBOW_BONE, ELBOW_TURN)
	_turn(skeleton, WRIST_BONE, WRIST_TURN)


# Turns the bone about a view-space axis: the axis is carried into the bone's
# own frame (through the skeleton's and the bone's current global rotation).
func _turn(skeleton: Skeleton3D, bone_name: String, turn: Vector3) -> void:
	var bone := skeleton.find_bone(bone_name)
	if bone < 0 or turn.is_zero_approx():
		return
	var view_to_skeleton := skeleton.global_basis.inverse() * _view_basis(skeleton)
	var bone_basis := skeleton.get_bone_global_pose(bone).basis.orthonormalized()
	var axis := (bone_basis.inverse() * (view_to_skeleton * turn.normalized())).normalized()
	var extra := Quaternion(axis, turn.length() * amount)
	skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone) * extra)


# The hand camera's rotation (the rig sits under it), or the world's.
func _view_basis(skeleton: Skeleton3D) -> Basis:
	var camera := skeleton.get_viewport().get_camera_3d()
	return camera.global_basis.orthonormalized() if camera else Basis.IDENTITY
