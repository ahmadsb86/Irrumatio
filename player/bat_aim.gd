class_name BatAim
extends SkeletonModifier3D

## Turns the first-person wrist so the held item points along `aim` (a
## direction in the hand camera's view space), on top of whatever pose the
## hand's AnimationTree played this frame. `amount` blends from the played
## pose (0) to fully aimed (1). The item's long axis is the hand slot's +Y
## (BatItem is built along +Y). Used for the heavy stab (ViewmodelMotion).
## Owning peer only; never sends RPCs.

const WRIST_BONE := "wrist.r"
const SLOT_BONE := "handslot.r"

## View-space direction the item points at amount 1 (-Z is into the screen).
var aim := Vector3(0.0, 0.0, -1.0)
## Extra turn of `aim` to the right on screen (radians, about the view's up
## axis), so a stab can curve on its way out.
var bend := 0.0
## 0..1
var amount := 0.0


func _process_modification() -> void:
	var skeleton := get_skeleton()
	if skeleton == null or amount <= 0.0:
		return
	var wrist := skeleton.find_bone(WRIST_BONE)
	var slot := skeleton.find_bone(SLOT_BONE)
	if wrist < 0 or slot < 0:
		return
	var view_to_skeleton := skeleton.global_basis.orthonormalized().inverse() * _view_basis(skeleton)
	var pointing := skeleton.get_bone_global_pose(slot).basis.orthonormalized().y
	var target := (view_to_skeleton * (Basis(Vector3.UP, -bend) * aim)).normalized()
	var arc := Quaternion(pointing.normalized(), target)  # shortest turn, in skeleton space
	var angle := arc.get_angle() * amount
	if is_zero_approx(angle):
		return
	# Carry the turn's axis into the wrist's own frame, like ArmWindup does.
	var wrist_basis := skeleton.get_bone_global_pose(wrist).basis.orthonormalized()
	var axis := (wrist_basis.inverse() * arc.get_axis()).normalized()
	skeleton.set_bone_pose_rotation(wrist, skeleton.get_bone_pose_rotation(wrist) * Quaternion(axis, angle))


# The hand camera's rotation (the rig sits under it), or the world's.
func _view_basis(skeleton: Skeleton3D) -> Basis:
	var camera := skeleton.get_viewport().get_camera_3d()
	return camera.global_basis.orthonormalized() if camera else Basis.IDENTITY
