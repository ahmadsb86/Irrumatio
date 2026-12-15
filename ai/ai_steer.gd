class_name AiSteer
extends RefCounted

## Carries out one macro plan (AiPlan.plan) tick by tick: held keys, turn and
## presses. An exact copy of rl/pilot.py for one player. A grenade throw aims,
## presses, holds the plan's `hold` ticks and lets go inside the decision. Walking follows the
## walk graph node to node; any other step needs ground ahead. Runs on the AI's
## own machine only, never sends or receives RPCs: its output goes through
## ReplayDriver.apply_action like a person's keys.

const TURN_RATE := deg_to_rad(900.0) / 165.0
const ARRIVE := 0.15
const OPP_STOP := 0.9
const GUARD_AHEAD := 0.4
const HIT_RANGE := 1.5
const BREAK_RANGE := 1.8
const BUILD_REACH := 1.5
const SWING_REACH := HIT_RANGE - 0.1
const SWING_YAW := 0.2
const SWING_PITCH := 0.35
const AIM_TOL := 0.06
## Attacks step to the far side of their own floor (rl/pilot.py FLANK_*).
const FLANK_RANGE := 2.2
const FLANK_GAP := 1.0
const FLANK_OFF := 0.3
const FLANK_DY := 0.6
const GROUND_TIME := 0.15
## sim/config.py CAMERA_OFFSET and SHAPE_OFFSET (player.tscn), turned with the yaw.
const CAMERA_OFFSET := Vector3(0.0, 0.112952545, -0.13091096)
const SHAPE_OFFSET := Vector3(0.0, -0.0760095, -0.04222749)
## Move bits for k = round(angle / 45 deg) from straight ahead, k = -4..4.
const KEYS: Array[int] = [2, 2 | 4, 4, 1 | 4, 1, 1 | 8, 8, 2 | 8, 2]

var plan: Dictionary
var waypoint := Vector3.ZERO
var built := false
var k := 0  # ticks into the decision
var pressed_at := -1  # a throw's press tick
var released := false


func start(p: Dictionary, nav: AiNav, node: Vector3i) -> void:
	plan = p
	waypoint = nav.centre(node)
	built = false
	k = 0
	pressed_at = -1
	released = false


static func turned(offset: Vector3, yaw: float) -> Vector3:
	var s := sin(yaw)
	var c := cos(yaw)
	return Vector3(offset.x * c + offset.z * s, offset.y, -offset.x * s + offset.z * c)


static func wrap_angle(a: float) -> float:
	return fposmod(a + PI, TAU) - PI


static func keys_for(v: Vector3, yaw: float) -> int:
	if Vector2(v.x, v.z).length() <= 1e-3:
		return 0
	var vf := -v.x * sin(yaw) - v.z * cos(yaw)
	var vr := v.x * cos(yaw) - v.z * sin(yaw)
	var k := clampi(roundi(atan2(vr, vf) / (PI / 4.0)), -4, 4)
	return KEYS[k + 4]


## [yaw, pitch, distance] to look from eye at point.
static func look_at(eye: Vector3, point: Vector3) -> Array:
	var d := point - eye
	var horiz := maxf(sqrt(d.x * d.x + d.z * d.z), 1e-4)
	return [atan2(-d.x, -d.z), atan2(d.y, horiz), d.length()]


## [bits, dyaw, dpitch] for this tick. me / opp: snapshot players (opp where this
## player believes it, AiMacroPilot); pieces: AiSenses.pieces.
func tick(me: Dictionary, opp: Dictionary, pieces: Array) -> Array:
	var nav: AiNav = plan["nav"]
	var to_goal: Dictionary = plan["to_goal"]
	var pos := AiObs.vec(me["pos"])
	var yaw := float(me["yaw"])
	var pitch := float(me["pitch"])
	var opp_pos := AiObs.vec(opp["pos"])
	var at := nav.node_of(pos)
	var node: Vector3i = at[0]
	var on: bool = at[1]
	var left := int(to_goal.get(node, AiNav.FAR))
	var on_path := on and left < AiNav.FAR
	var nxt := node
	var has_next := false
	if on_path and left > 0:
		var best := 1 << 30
		for n: Vector3i in nav.neighbours(node, true):
			if int(to_goal.get(n, AiNav.FAR)) == left - 1 and nav.flat(n) < best:
				best = nav.flat(n)
				nxt = n
				has_next = true
	var at_goal := on and left == 0
	if on:
		waypoint = nav.centre(nxt) if has_next else nav.centre(plan["goal"]) + plan["offset"]
	var v := waypoint - pos
	v.y = 0.0
	var here := at_goal and v.length() < ARRIVE
	if not plan["walk"] or here:
		v = Vector3.ZERO
	var to_opp := opp_pos - pos
	to_opp.y = 0.0
	var direct: bool = plan["stop_near_opp"] and not on_path
	if direct:
		v = to_opp
	if plan["stop_near_opp"] and to_opp.length() < OPP_STOP:
		v = Vector3.ZERO
	var flank: bool = plan["stop_near_opp"] and on and to_opp.length() < FLANK_RANGE
	flank = flank and absf(opp_pos.y - pos.y) < FLANK_DY
	if flank:
		var side := 1.0 if pos.z >= opp_pos.z else -1.0
		var toward := 1.0 if opp_pos.x >= pos.x else -1.0
		var fv := Vector3(opp_pos.x - toward * FLANK_GAP - pos.x, 0.0, nav.centre(node).z + side * FLANK_OFF - pos.z)
		v = fv if fv.length() > ARRIVE / 3.0 else Vector3.ZERO
	if (direct or flank or not (on_path and has_next)) and not _ground_ahead(nav, pos, v):
		v = Vector3.ZERO
	if int(plan["nudge"]) >= 0:
		v = plan["nudge_vec"] if int(plan["nudge"]) > 0 else Vector3.ZERO
	var bits := keys_for(v, yaw) | (ReplayClip.BIT_JUMP if plan["jump"] else 0)
	var eye := pos + turned(CAMERA_OFFSET, yaw)
	var o := look_at(eye, opp_pos + turned(SHAPE_OFFSET, float(opp["yaw"])))
	var pt := look_at(eye, plan["point"])
	var want_yaw := yaw
	var want_pitch := pitch
	if v.length() > 1e-3:
		want_yaw = atan2(-v.x, -v.z)
		want_pitch = 0.0
	var aim := int(plan["aim"])
	if aim == 1 or aim == 3:
		want_yaw = o[0]
		want_pitch = o[1]
	if aim == 2 and at_goal:
		want_yaw = pt[0]
		want_pitch = pt[1]
	if int(plan["throw"]) >= 2:
		want_yaw = look_at(eye, plan["throw_at"])[0]
		want_pitch = float(plan["throw_pitch"])
	var err_yaw := wrap_angle(want_yaw - yaw)
	var err_pitch := want_pitch - pitch
	bits |= _press(me, opp, pieces, at_goal, err_yaw, err_pitch, o[2], pt[2])
	bits |= _throw(err_yaw, err_pitch)
	k += 1
	return [bits, clampf(err_yaw, -TURN_RATE, TURN_RATE), clampf(err_pitch, -TURN_RATE, TURN_RATE)]


func _ground_ahead(nav: AiNav, pos: Vector3, v: Vector3) -> bool:
	var flat := Vector3(v.x, 0.0, v.z)
	var ahead := pos + flat / maxf(flat.length(), 1e-6) * GUARD_AHEAD
	var c := AiNav.base_cell(ahead)
	if not nav.inside(c):
		return false
	var below := c - AiNav.UP if c.y > nav.origin.y else c
	return nav.has_any(c) or nav.has_any(below)


func _press(
	me: Dictionary, opp: Dictionary, pieces: Array, at_goal: bool, ey: float, ep: float, o_dist: float, pt_dist: float
) -> int:
	var aim := int(plan["aim"])
	var press := int(plan["press"])
	var can_attack := bool(me["can_attack"])
	var swing := aim == 3 and can_attack and not bool(opp["pending"]) and o_dist < SWING_REACH
	swing = swing and int(plan["throw"]) == 0
	swing = swing and absf(ey) < SWING_YAW and absf(ep) < SWING_PITCH
	var aimed := aim == 2 and at_goal and absf(ey) < AIM_TOL and absf(ep) < AIM_TOL
	var filled := _filled(pieces, plan["target"])
	var is_break := (press & (ReplayClip.BIT_ATTACK | ReplayClip.BIT_HEAVY)) != 0
	var breaking := aimed and is_break and filled and can_attack and pt_dist < BREAK_RANGE - 0.05
	var grounded := float(me["grounded"]) >= GROUND_TIME
	var building := aimed and not is_break and not filled and grounded and pt_dist < BUILD_REACH - 0.05
	building = building and not built
	built = built or building
	return press if swing or breaking or building else 0


## Drop a smoke on the first tick; or aim, press, hold `hold` ticks, let go.
func _throw(err_yaw: float, err_pitch: float) -> int:
	var kind := int(plan["throw"])
	var last := AiMacroPilot.DECISION_TICKS - 1
	var hold := int(plan["hold"])
	var drop := kind == 1 and k == 0
	var throwing := kind >= 2
	var aimed := absf(err_yaw) < AIM_TOL and absf(err_pitch) < AIM_TOL
	var late := k >= last - hold
	var press := throwing and pressed_at < 0 and (aimed or late) and k < last
	if press:
		pressed_at = k
	var held := pressed_at >= 0
	var let_go := throwing and held and not press and not released and (k - pressed_at >= hold or k == last)
	released = released or let_go
	var bits := int(plan["press"]) if drop or press else 0
	return bits | (ReplayClip.BIT_RELEASE if let_go else 0)


static func _filled(pieces: Array, cell: Vector3i) -> bool:
	for piece: Array in pieces:
		if int(piece[0]) == cell.x and int(piece[1]) == cell.y and int(piece[2]) == cell.z:
			return true
	return false
