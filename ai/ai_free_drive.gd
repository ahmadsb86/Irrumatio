class_name AiFreeDrive
extends RefCounted

## The free bot's hands (sim/cpp/fb/fb_pilot.cpp): turns one decision's head
## choices into each tick's keys, turn and presses. Swings, throw starts,
## drops and releases press on the decision's first tick; turning is spread
## over the decision at 900 deg/s; a build turns onto its cell by itself and
## presses once it is aimed. Keep in step with fb_pilot.cpp.

const MV_KEEP := 0
const MV_STOP := 1
const MV_GOTO := 2
const MV_JUMP := 3
const TDX0 := -4
const TDZ0 := -5
const TDY0 := -2
const YAW_DEG: Array[float] = [0, 5, -5, 10, -10, 20, -20, 45, -45, 90, -90]
const PITCH_DEG: Array[float] = [0, 5, -5, 10, -10, 20, -20, 40, -40]
const A_LIGHT := 1
const A_HEAVY := 2
const A_BUILD := 3
const A_BAT := 4
const A_SMOKE := 5
const A_DROP := 6
const A_IMPULSE := 7
const A_RELEASE := 8
const ARRIVE := 0.15
const GUARD_AHEAD := 0.4
const AIM_TOL := 0.06
const JUMP_TICKS := 3
const KEYS: Array[int] = [
	ReplayClip.BIT_BACK,
	ReplayClip.BIT_BACK | ReplayClip.BIT_LEFT,
	ReplayClip.BIT_LEFT,
	ReplayClip.BIT_FORWARD | ReplayClip.BIT_LEFT,
	ReplayClip.BIT_FORWARD,
	ReplayClip.BIT_FORWARD | ReplayClip.BIT_RIGHT,
	ReplayClip.BIT_RIGHT,
	ReplayClip.BIT_BACK | ReplayClip.BIT_RIGHT,
	ReplayClip.BIT_BACK,
]

var nav := AiFreeNav.new()
var has_tgt := false
var tgt := Vector3i.ZERO
var jump := false
var act := 0
var build := 0
var built := false
var build_pt := Vector3.ZERO
var yaw_left := 0.0
var pitch_left := 0.0
var waypoint := Vector3.ZERO


static func turn_rate() -> float:
	return deg_to_rad(900.0) / Engine.physics_ticks_per_second


## pilot_begin: a new decision `a` (one choice per head) for player p of snap.
func begin(snap: Dictionary, p: int, a: Array) -> void:
	var me: Dictionary = snap["players"][p]
	var pos := AiFreeObs._v(me["pos"])
	var mv := int(a[0])
	jump = mv == MV_JUMP
	if mv == MV_STOP:
		has_tgt = false
	if mv == MV_GOTO:
		var c := AiFreeNav.feet_cell(pos)
		var s := 1 if p == 0 else -1
		tgt = Vector3i(c.x + s * (TDX0 + int(a[1])), c.y + TDY0 + int(a[3]), c.z + s * (TDZ0 + int(a[2])))
		has_tgt = true
	yaw_left = deg_to_rad(YAW_DEG[int(a[4])])
	pitch_left = deg_to_rad(PITCH_DEG[int(a[5])])
	act = int(a[6])
	build = int(a[7])
	built = false
	if act == A_BUILD:
		build_pt = AiFreeSenses.build_target(me, build)[1]
	nav.plan(pos, snap["pieces"], has_tgt, tgt)
	waypoint = pos


## Re-plans with the current target only (at a decision, before observing).
func replan(snap: Dictionary, p: int) -> void:
	nav.plan(AiFreeObs._v(snap["players"][p]["pos"]), snap["pieces"], has_tgt, tgt)


## pilot_tick: [bits, dyaw, dpitch] for tick k of the decision.
func tick(me: Dictionary, k: int) -> Array:
	var bits := _move_keys(me, k)
	var rate := turn_rate()
	var ty := 0.0
	var tp := 0.0
	var yaw := float(me["yaw"])
	var pitch := float(me["pitch"])
	if act == A_BUILD and not built:
		var look := AiSteer.look_at(AiFreeObs._v(me["eye"]), build_pt)
		var ey := AiSteer.wrap_angle(float(look[0]) - yaw)
		var ep := float(look[1]) - pitch
		ty = clampf(ey, -rate, rate)
		tp = clampf(ep, -rate, rate)
		var aimed := absf(ey) < AIM_TOL and absf(ep) < AIM_TOL
		var grounded := float(me["grounded"]) >= BuildController.GROUND_TIME_TO_BUILD
		if aimed and grounded and float(look[2]) < PlacementRules.BUILD_REACH - 0.05:
			bits |= ReplayClip.BIT_RAMP if build / 3 == 1 else ReplayClip.BIT_FLOOR
			built = true
	else:
		ty = clampf(yaw_left, -rate, rate)
		tp = clampf(pitch_left, -rate, rate)
		yaw_left -= ty
		pitch_left -= tp
	if k == 0:
		bits |= _act_bits()
	return [bits, ty, tp]


func _act_bits() -> int:
	match act:
		A_LIGHT:
			return ReplayClip.BIT_EQUIP_BAT | ReplayClip.BIT_ATTACK
		A_HEAVY:
			return ReplayClip.BIT_EQUIP_BAT | ReplayClip.BIT_HEAVY
		A_BAT:
			return ReplayClip.BIT_THROW
		A_SMOKE:
			return ReplayClip.BIT_EQUIP_SMOKE | ReplayClip.BIT_ATTACK
		A_DROP:
			return ReplayClip.BIT_EQUIP_SMOKE | ReplayClip.BIT_HEAVY
		A_IMPULSE:
			return ReplayClip.BIT_EQUIP_IMPULSE | ReplayClip.BIT_ATTACK
		A_RELEASE:
			return ReplayClip.BIT_RELEASE | ReplayClip.BIT_THROW_RELEASE
	return 0


func _move_keys(me: Dictionary, k: int) -> int:
	var pos := AiFreeObs._v(me["pos"])
	var nd := nav.node_of(pos)
	var on: bool = nd[0]
	var u := AiFreeNav.wi(nd[1], nd[2], nd[3]) if on else -1
	var left := int(nav.to_goal[u]) if on else AiFreeNav.FAR
	var beyond := false  # walking off the graph toward the target (a jump)
	if on and left < AiFreeNav.FAR:
		var to := Vector3.ZERO
		if left > 0:
			var best := AiFreeNav.NW
			for v: int in nav.edges(u, true):
				if int(nav.to_goal[v]) == left - 1 and v < best:
					best = v
			to = nav.centre(best if best < AiFreeNav.NW else nav.goal)
		elif not nav.goal_is_tgt and jump:
			to = Vector3(tgt)
			beyond = true
		else:
			to = nav.centre(nav.goal)
		waypoint = to
	var v := Vector3(waypoint.x - pos.x, 0.0, waypoint.z - pos.z)
	var here := on and left == 0 and not beyond and v.length() < ARRIVE
	if not has_tgt or here or nav.goal < 0:
		v = Vector3.ZERO
	if not jump and not _ground_ahead(pos, v):
		v = Vector3.ZERO
	var bits := keys_for(v, float(me["yaw"]))
	if jump and k < JUMP_TICKS:
		bits |= ReplayClip.BIT_JUMP
	return bits


static func keys_for(v: Vector3, yaw: float) -> int:
	if Vector2(v.x, v.z).length() <= 1e-3:
		return 0
	var vf := -v.x * sin(yaw) - v.z * cos(yaw)
	var vr := v.x * cos(yaw) - v.z * sin(yaw)
	return KEYS[clampi(roundi(atan2(vr, vf) / (PI / 4.0)), -4, 4) + 4]


func _ground_ahead(pos: Vector3, v: Vector3) -> bool:
	var n := Vector2(v.x, v.z).length()
	if n < 1e-6:
		return true
	var c := AiFreeNav.feet_cell(Vector3(pos.x + v.x / n * GUARD_AHEAD, pos.y, pos.z + v.z / n * GUARD_AHEAD))
	var idx := nav.index(c)
	if not idx[0]:
		return false
	var by := maxi(int(idx[2]) - 1, 0)
	var here := nav.g[AiFreeNav.wi(idx[1], idx[2], idx[3])] & AiFreeNav.G_ANY
	return here != 0 or (nav.g[AiFreeNav.wi(idx[1], by, idx[3])] & AiFreeNav.G_ANY) != 0
