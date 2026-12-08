class_name ArmWindup
extends SkeletonModifier3D

## Pulls the first-person arm back over the shoulder while a bat throw
## charges. Runs after the hand's AnimationTree each frame and turns the
## shoulder, elbow and wrist bones on top of whatever pose it played, by `amount`
## (0 = untouched, 1 = fully drawn back). Owning peer only; never sends RPCs.

const SHOULDER_BONE := "upperarm.r"
const ELBOW_BONE := "lowerarm.r"
const WRIST_BONE := "wrist.r"
## Extra turn at full charge for each bone, as Euler angles (radians) in the
## bone's own space. Tuned by eye on the viewmodel.
const SHOULDER_TURN := Vector3(-1.0, 0.0, 0.0)  # drops the hand to the lower right
const ELBOW_TURN := Vector3(0.0, 0.0, -0.5)
const WRIST_TURN := Vector3(0.0, 0.0, 0.25)  # leans the bat back over the shoulder

## 0..1; the arm follows it.
var amount := 0.0


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if skeleton == null or amount <= 0.0:
		return
	_turn(skeleton, SHOULDER_BONE, SHOULDER_TURN)
	_turn(skeleton, ELBOW_BONE, ELBOW_TURN)
	_turn(skeleton, WRIST_BONE, WRIST_TURN)


func _turn(skeleton: Skeleton3D, bone_name: String, turn: Vector3) -> void:
	var bone := skeleton.find_bone(bone_name)
	if bone < 0:
		return
	var extra := Quaternion.from_euler(turn * amount)
	skeleton.set_bone_pose_rotation(bone, skeleton.get_bone_pose_rotation(bone) * extra)
