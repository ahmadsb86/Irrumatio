class_name ViewmodelMotion
extends RefCounted

## First-person viewmodel moves played by code on top of the hand's
## AnimationTree (the light swing is a clip, ViewmodelClips):
## - the stab (the light swing): the arm drives forward and up with the bat pointed ahead.
##   It reaches full extension almost at once (the hit lands on the click),
##   curving out to the right and back on the way,
##   overshoots a little for punch, then eases back slowly over the rest of
##   the light cooldown, so it is home exactly when you can swing again;
## - the equip rise when switching items: the arm comes up from below the
##   screen while the item twirls one full turn. The bat turns about the
##   view's left-right axis (seen from the left: clockwise, so it goes down,
##   then forward, then up); the build tool flips about its own axis.
## Visual only and not synced. Owning peer only; never sends RPCs.

const EQUIP_TIME := 0.42
## Camera-space metres the arm starts below its rest, and how far it starts
## pitched down (radians), so it swings up into view rather than sliding.
const EQUIP_DROP := 0.3
const EQUIP_TILT := 0.45
## The build tool's own axis it flips about while equipping.
const FLIP_AXIS := Vector3.RIGHT

## Stab timing (seconds): out to full reach, a short hold, then a slow ease
## back that ends just as the heavy cooldown does.
const STAB_OUT := 0.1
const STAB_HOLD := 0.06
const STAB_BACK := AttackRules.LIGHT_COOLDOWN - STAB_OUT - STAB_HOLD
## On the way out the bat curves right and back (a banana-shaped path): the
## most it turns right, in radians, halfway out.
const STAB_BEND := 0.5
## How far the thrust overshoots full reach before settling (ease-out-back).
const STAB_OVERSHOOT := 2.2
## Camera-space thrust of the whole arm at full reach: forward and up.
const STAB_REACH := Vector3(-0.02, 0.1, -0.13)
## Where the bat points at full reach (view space): ahead and well up, in
## toward the crosshair. Tuned by eye.
const STAB_AIM := Vector3(-0.1, 0.9, -1.0)

var stab_pose: BatAim
var _rig: Node3D
var _rest: Transform3D
## Seconds into the current equip / stab; negative when none is playing.
var _equip_time := -1.0
var _stab_time := -1.0
var _spin_item: Node3D
## True: _spin_item turns about the view's left-right axis; false: about FLIP_AXIS.
var _spin_on_view_axis := false


func _init(skeleton: Skeleton3D) -> void:
	_rig = skeleton.get_parent() as Node3D
	_rest = _rig.transform
	stab_pose = BatAim.new()
	stab_pose.name = "StabPose"
	stab_pose.aim = STAB_AIM
	skeleton.add_child(stab_pose)


## Raise the arm into view while `spin_item` twirls a full turn, about the
## view's left-right axis (`on_view_axis`) or its own FLIP_AXIS.
func play_equip(spin_item: Node3D, on_view_axis: bool) -> void:
	_reset_spin()
	_spin_item = spin_item
	_spin_on_view_axis = on_view_axis
	_equip_time = 0.0


func play_stab() -> void:
	_stab_time = 0.0


func is_equipping() -> bool:
	return _equip_time >= 0.0


func is_stabbing() -> bool:
	return _stab_time >= 0.0


## Call once per rendered frame.
func tick(delta: float) -> void:
	var rise := 1.0  # 0 = below the screen, 1 = at rest
	if is_equipping():
		_equip_time += delta
		var t := minf(_equip_time / EQUIP_TIME, 1.0)
		rise = 1.0 - pow(1.0 - t, 3.0)  # fast out of the bottom, settling at rest
		if _spin_item:
			_spin_item.basis = Basis(_spin_axis(), TAU * rise)
		if t >= 1.0:
			_equip_time = -1.0
			_reset_spin()
	var reach := 0.0
	if is_stabbing():
		_stab_time += delta
		reach = _stab_reach(_stab_time)
		stab_pose.bend = STAB_BEND * sin(PI * minf(_stab_time / STAB_OUT, 1.0))
		if _stab_time >= STAB_OUT + STAB_HOLD + STAB_BACK:
			_stab_time = -1.0
			reach = 0.0
		stab_pose.amount = minf(reach, 1.0)  # only the thrust overshoots, not the aim
	var drop := 1.0 - rise
	var shift := Vector3(0.0, -EQUIP_DROP * drop, 0.0) + STAB_REACH * reach
	var offset := Transform3D(Basis(Vector3.RIGHT, -EQUIP_TILT * drop), shift)
	_rig.transform = offset * _rest


# 0..1 reach `time` seconds into the stab.
static func _stab_reach(time: float) -> float:
	if time < STAB_OUT:
		var u := time / STAB_OUT - 1.0
		return 1.0 + (STAB_OVERSHOOT + 1.0) * u * u * u + STAB_OVERSHOOT * u * u
	if time < STAB_OUT + STAB_HOLD:
		return 1.0
	var back := clampf((time - STAB_OUT - STAB_HOLD) / STAB_BACK, 0.0, 1.0)
	return (1.0 - back) * (1.0 - back)  # leaves at once, settles gently


# The item's spin axis in its parent's frame (the hand slot), which moves
# with the hand, so it is worked out again each frame.
func _spin_axis() -> Vector3:
	var camera := _spin_item.get_viewport().get_camera_3d()
	var parent := _spin_item.get_parent() as Node3D
	if not _spin_on_view_axis or camera == null or parent == null:
		return FLIP_AXIS
	return (parent.global_basis.orthonormalized().inverse() * camera.global_basis.x).normalized()


func _reset_spin() -> void:
	if _spin_item:
		_spin_item.basis = Basis.IDENTITY
	_spin_item = null
