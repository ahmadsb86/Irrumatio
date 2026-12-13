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
##   screen. The build tool flips one turn about its own axis in the hand.
##   The bat is tossed: partway up the hand lets go, the bat flies up and
##   falls back on a gravity arc while turning once about the view's
##   left-right axis (seen from the left: clockwise, so it goes down, then
##   forward, then up) around its middle, and the hand dips as it catches it.
## Visual only and not synced. Owning peer only; never sends RPCs.

const EQUIP_TIME := 0.42
## The arm's rise when taking out the bat (quicker, so the toss stays snappy).
const BAT_RISE_TIME := 0.34
## Camera-space metres the arm starts below its rest, and how far it starts
## pitched down (radians), so it swings up into view rather than sliding.
const EQUIP_DROP := 0.3
const EQUIP_TILT := 0.45
## The build tool's own axis it flips about while equipping.
const FLIP_AXIS := Vector3.RIGHT
## Bat toss (seconds): the hand lets go this far into the rise, the bat is in
## the air for TOSS_FLIGHT, and it peaks TOSS_HEIGHT camera-space metres up,
## TOSS_APEX of the way through the flight. The fall is shorter than the rise
## (stronger pull down), so it drops back into the hand snappily.
const TOSS_START := 0.05
const TOSS_FLIGHT := 0.2
const TOSS_HEIGHT := 0.22
const TOSS_APEX := 0.58
## Power of the fall's curve: above 2 it keeps speeding up into the catch.
const TOSS_FALL_POWER := 4.5
## The whole bat equip, release to catch.
const BAT_EQUIP_TIME := TOSS_START + TOSS_FLIGHT
## The point on the bat (its own frame) it spins around in the air: about its
## balance point, up the barrel from the grip.
const TOSS_PIVOT := Vector3(0.0, 0.35, 0.0)
## How far (camera-space metres) the hand gives under the catch, and for how long.
const CATCH_DIP := 0.035
const CATCH_TIME := 0.1

## Stab timing (seconds): out to full reach, a short hold, then a slow ease
## back that ends just as the heavy cooldown does.
const STAB_OUT := 0.08
const STAB_HOLD := 0.05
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
## True: _spin_item is tossed and turns about the view's left-right axis;
## false: it flips in the hand about FLIP_AXIS.
var _spin_on_view_axis := false


func _init(skeleton: Skeleton3D) -> void:
	_rig = skeleton.get_parent() as Node3D
	_rest = _rig.transform
	stab_pose = BatAim.new()
	stab_pose.name = "StabPose"
	stab_pose.aim = STAB_AIM
	skeleton.add_child(stab_pose)


## Raise the arm into view while `spin_item` turns a full turn: tossed and
## caught, about the view's left-right axis (`on_view_axis`), or flipped in
## the hand about its own FLIP_AXIS.
func play_equip(spin_item: Node3D, on_view_axis: bool) -> void:
	_reset_spin()
	_spin_item = spin_item
	_spin_on_view_axis = on_view_axis
	_equip_time = 0.0


func play_stab() -> void:
	_stab_time = 0.0


func is_equipping() -> bool:
	return _equip_time >= 0.0


## Seconds the current equip lasts.
func equip_length() -> float:
	return maxf(BAT_EQUIP_TIME + CATCH_TIME * 0.5, BAT_RISE_TIME) if _spin_on_view_axis else EQUIP_TIME


func is_stabbing() -> bool:
	return _stab_time >= 0.0


## Call once per rendered frame.
func tick(delta: float) -> void:
	var rise := 1.0  # 0 = below the screen, 1 = at rest
	var dip := 0.0
	if is_equipping():
		_equip_time += delta
		rise = 1.0 - _drop(_equip_time)  # fast out of the bottom, settling at rest
		if _spin_item and _spin_on_view_axis and _equip_time >= BAT_EQUIP_TIME:
			_reset_spin()  # caught: back in the hand
			dip = _catch_dip(_equip_time)
		elif _spin_item and _spin_on_view_axis:
			dip = _toss(_equip_time)
		elif _spin_on_view_axis:
			dip = _catch_dip(_equip_time)
		elif _spin_item:
			_spin_item.basis = Basis(FLIP_AXIS, TAU * rise)
		if _equip_time >= equip_length():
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
	var shift := Vector3(0.0, -EQUIP_DROP * drop - CATCH_DIP * dip, 0.0) + STAB_REACH * reach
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


# Places the tossed bat `time` seconds into its equip; returns how far (0..1)
# the hand is giving under the catch. Before TOSS_START it sits in the hand.
# In the air its height rises on a parabola and falls on a steeper curve that
# keeps accelerating into the catch, measured from where the hand let
# go, so the hand still rising under it doesn't carry it; it turns at a
# steady rate.
func _toss(time: float) -> float:
	var camera := _spin_item.get_viewport().get_camera_3d()
	var parent := _spin_item.get_parent() as Node3D
	if camera == null or parent == null:
		return 0.0
	var air := clampf((time - TOSS_START) / TOSS_FLIGHT, 0.0, 1.0)
	# View axes in the hand slot's frame, which moves with the hand.
	var to_local := parent.global_basis.inverse()
	var axis := (to_local * camera.global_basis.x).normalized()
	var up := to_local * camera.global_basis.y
	var spin := Basis(axis, TAU * air)
	# The hand rises `lift` while the bat is up; the bat's own path (a parabola
	# plus a steady climb, so still one gravity arc) ends back in the hand.
	var lift := EQUIP_DROP * (_drop(TOSS_START) - _drop(BAT_EQUIP_TIME))
	var hand_rise := EQUIP_DROP * (_drop(TOSS_START) - _drop(time))
	var height := _toss_height(air) + lift * air - hand_rise
	_spin_item.basis = spin
	_spin_item.position = up * height + TOSS_PIVOT - spin * TOSS_PIVOT
	return _catch_dip(time)


# 0..1 the hand gives under the catch `time` seconds into a bat equip: a
# short dip centred on the moment the bat lands.
static func _catch_dip(time: float) -> float:
	var since := time - BAT_EQUIP_TIME + CATCH_TIME * 0.5
	if since <= 0.0 or since >= CATCH_TIME:
		return 0.0
	return sin(PI * since / CATCH_TIME)


# 0..1 the bat has risen at `air` (0..1) through its flight.
static func _toss_height(air: float) -> float:
	if air < TOSS_APEX:
		var up := 1.0 - air / TOSS_APEX
		return TOSS_HEIGHT * (1.0 - up * up)
	var down := (air - TOSS_APEX) / (1.0 - TOSS_APEX)
	return TOSS_HEIGHT * (1.0 - pow(down, TOSS_FALL_POWER))


# How far (0..1) below rest the rising arm is `time` seconds into an equip.
func _drop(time: float) -> float:
	var length := BAT_RISE_TIME if _spin_on_view_axis else EQUIP_TIME
	return pow(1.0 - minf(time / length, 1.0), 3.0)


func _reset_spin() -> void:
	if _spin_item:
		_spin_item.transform = Transform3D.IDENTITY
	_spin_item = null
