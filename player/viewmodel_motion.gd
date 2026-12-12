class_name ViewmodelMotion
extends RefCounted

## First-person viewmodel moves played by code on top of the hand's
## AnimationTree (the light swing is a clip, ViewmodelClips):
## - the heavy stab: the arm thrusts forward with the bat pointed ahead. It
##   reaches full extension almost at once, since the hit lands on the click;
## - the equip rise when switching items: the arm comes up from below the
##   screen. The bat twirls one full turn on the way up; the build tool doesn't.
## Visual only and not synced. Owning peer only; never sends RPCs.

const EQUIP_TIME := 0.34
## Camera-space metres the arm starts below its rest, and how far it starts
## pitched down (radians), so it swings up into view rather than sliding.
const EQUIP_DROP := 0.3
const EQUIP_TILT := 0.45
## The item's own axis it twirls about while equipping (the bat flips end over end).
const SPIN_AXIS := Vector3.RIGHT

## Stab timing (seconds): out to full reach, held, then back to idle.
const STAB_OUT := 0.06
const STAB_HOLD := 0.1
const STAB_BACK := 0.34
## Camera-space thrust of the whole arm at full reach.
const STAB_REACH := Vector3(0.02, -0.05, -0.22)
## Where the bat points at full reach (view space): straight ahead, a touch up and in
## toward the crosshair. Tuned by eye.
const STAB_AIM := Vector3(-0.1, 0.12, -1.0)

var stab_pose: BatAim
var _rig: Node3D
var _rest: Transform3D
## Seconds into the current equip / stab; negative when none is playing.
var _equip_time := -1.0
var _stab_time := -1.0
var _spin_item: Node3D


func _init(skeleton: Skeleton3D) -> void:
	_rig = skeleton.get_parent() as Node3D
	_rest = _rig.transform
	stab_pose = BatAim.new()
	stab_pose.name = "StabPose"
	stab_pose.aim = STAB_AIM
	skeleton.add_child(stab_pose)


## Raise the arm into view; `spin_item` (or null) twirls on the way up.
func play_equip(spin_item: Node3D) -> void:
	_reset_spin()
	_spin_item = spin_item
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
			_spin_item.basis = Basis(SPIN_AXIS, TAU * rise)
		if t >= 1.0:
			_equip_time = -1.0
			_reset_spin()
	var reach := 0.0
	if is_stabbing():
		_stab_time += delta
		reach = _stab_reach(_stab_time)
		if _stab_time >= STAB_OUT + STAB_HOLD + STAB_BACK:
			_stab_time = -1.0
			reach = 0.0
		stab_pose.amount = reach
	var drop := 1.0 - rise
	var shift := Vector3(0.0, -EQUIP_DROP * drop, 0.0) + STAB_REACH * reach
	var offset := Transform3D(Basis(Vector3.RIGHT, -EQUIP_TILT * drop), shift)
	_rig.transform = offset * _rest


# 0..1 reach `time` seconds into the stab.
static func _stab_reach(time: float) -> float:
	if time < STAB_OUT:
		var t := time / STAB_OUT
		return 1.0 - (1.0 - t) * (1.0 - t)
	if time < STAB_OUT + STAB_HOLD:
		return 1.0
	var back := clampf((time - STAB_OUT - STAB_HOLD) / STAB_BACK, 0.0, 1.0)
	return 1.0 - back * back * (3.0 - 2.0 * back)  # smoothstep back to idle


func _reset_spin() -> void:
	if _spin_item:
		_spin_item.basis = Basis.IDENTITY
	_spin_item = null
