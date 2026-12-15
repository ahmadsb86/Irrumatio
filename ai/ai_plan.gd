class_name AiPlan
extends RefCounted

## The macro options for one player: which are allowed now (the mask) and what
## each turns into. An exact copy of rl/options.py, rl/macro.py and
## rl/macro_goals.py. All in the player's mirrored frame (+x toward the
## opponent's spawn): player 1's x and z are flipped. Runs on the AI's own
## machine only, never sends or receives RPCs.

const WAIT := 0
const NUDGE := 1
const GOTO := 19
const CELLS := AiObs.GRID_X * AiObs.GRID_Y * AiObs.GRID_Z
const SPOTS := 5
const SPOT_OFF := 0.3
const GOTO_N := CELLS * SPOTS
const PUSH := GOTO + GOTO_N
const CHASE := PUSH + 1
const RETREAT := CHASE + 1
const AROUND := RETREAT + 1
const ATTACK := AROUND + 1
const BREAK := ATTACK + 3
const BUILD := BREAK + 3
const SUICIDE := BUILD + 8
const HEAVY := SUICIDE + 1
const SMOKE := HEAVY + 1
const SMOKE_AT := SMOKE + 1
const IMPULSE_AT := SMOKE_AT + 1
const COUNT := IMPULSE_AT + 1
const ADVANCE: Array[int] = [PUSH, CHASE, RETREAT, AROUND]
const CATEGORIES: Array[int] = [
	WAIT, NUDGE, GOTO, PUSH, CHASE, RETREAT, AROUND, ATTACK, BREAK, BUILD, SUICIDE, HEAVY, SMOKE, SMOKE_AT, IMPULSE_AT
]
const NAMES: Array[String] = [
	"wait",
	"nudge",
	"go to",
	"push",
	"chase",
	"retreat",
	"around",
	"attack",
	"break",
	"build",
	"suicide",
	"heavy",
	"drop smoke",
	"smoke at them",
	"impulse at them",
]
const CAT_GOTO := 2
const CAT_ATTACK := 7
const CAT_BREAK := 8
const CAT_BUILD := 9
const CAT_HEAVY := 11
## Breaking uses heavy swings: one breaks a piece (rl/macro.py BREAK_PRESS).
const BREAK_PRESS := ReplayClip.BIT_EQUIP_BAT | ReplayClip.BIT_HEAVY
const DIRS: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const BREAK_SEARCH := 3
const OPP_NEAR := 2.5
const SPAWN_ROOM := 64  # frontier score: x counts this much more than a move

var nav: AiNav
var me := 0
var s := 1
var node := Vector3i.ZERO
var on := false
var live := false
var from_me: Dictionary = {}
var mask := PackedByteArray()
var goals: Dictionary = {}  # option -> [goal node, ok]
var opp_node := Vector3i.ZERO
var opp_on := false
var break_cells: Array[Vector3i] = []
var build_cells: Array[Vector3i] = []
var build_points: Array[Vector3] = []
var edge_dir := Vector3.ZERO
var chase_attack := false
## Per ADVANCE option: 0 walk to the frontier, 1 break adv_cell, 2 build a floor there.
var adv_act: Array[int] = [0, 0, 0, 0]
var adv_cell: Array[Vector3i] = [Vector3i.ZERO, Vector3i.ZERO, Vector3i.ZERO, Vector3i.ZERO]
## Throws (AiThrow.solve at the believed opponent): charge ticks, pitch, aim point.
var throw_hold := 1
var throw_pitch := 0.0
var throw_at := Vector3.ZERO
var _snap: Dictionary


static func category(option: int) -> int:
	var c := 0
	for i in range(1, CATEGORIES.size()):
		if option >= CATEGORIES[i]:
			c = i
	return c


## The obs grid cell k (AiObs grid order) as a world cell, for this player.
func grid_cell(k: int) -> Vector3i:
	var ix := k / (AiObs.GRID_Y * AiObs.GRID_Z)
	var iy := (k / AiObs.GRID_Z) % AiObs.GRID_Y
	var iz := k % AiObs.GRID_Z
	var c := AiNav.base_cell(_pos(me))
	return c + Vector3i(s * (ix + AiObs.GRID_X0), iy + AiObs.GRID_Y0, s * (iz + AiObs.GRID_Z0))


func _pos(p: int) -> Vector3:
	return AiObs.vec(_snap["players"][p]["pos"])


## `snap` must hold "memory" (AiSight): the planner works from where this
## player last saw its opponent, as rl/macro.py does.
static func observe(raw: Dictionary, me_index: int) -> AiPlan:
	var snap := AiSight.believed(raw, me_index)
	var pl := AiPlan.new()
	pl._snap = snap
	pl.me = me_index
	pl.s = 1 if me_index == 0 else -1
	var mine: Dictionary = snap["players"][me_index]
	pl.nav = AiNav.around(pl._pos(me_index), snap["pieces"])
	var n := pl.nav.node_of(pl._pos(me_index))
	pl.node = n[0]
	pl.on = n[1]
	pl.from_me = pl.nav.distances(pl.node) if pl.on else {}
	pl.live = not bool(mine["pending"]) and float(mine["respawn_left"]) <= 0.0
	pl.mask.resize(COUNT)
	pl.mask[WAIT] = 1
	for k in 18:
		pl.mask[NUDGE + k] = 1 if pl.live else 0
	for k in CELLS:
		var ok := pl.live and pl.reaches(pl.grid_cell(k))
		for j in SPOTS:
			pl.mask[GOTO + k * SPOTS + j] = 1 if ok else 0
	AiPlanGoals.fill(pl, snap)
	pl.goals[HEAVY] = pl.goals[ATTACK]
	for opt: int in pl.goals:
		pl.mask[opt] = 1 if bool(pl.goals[opt][1]) and pl.live else 0
	pl._open_edge()
	pl.mask[SUICIDE] = 1 if pl.edge_dir != Vector3.ZERO and pl.on and pl.live else 0
	AiThrow.fill(pl, snap)
	return pl


func reaches(c: Vector3i) -> bool:
	return nav.inside(c) and from_me.has(c)


func moves_to(c: Vector3i) -> int:
	return int(from_me.get(c, AiNav.FAR))


func _open_edge() -> void:
	edge_dir = Vector3.ZERO
	for d: Vector3i in [Vector3i(0, 0, 1), Vector3i(0, 0, -1), Vector3i(1, 0, 0), Vector3i(-1, 0, 0)]:
		var side := node + d
		var below := side - AiNav.UP
		var empty := not (nav.inside(side) and nav.has_any(side)) and not (nav.inside(below) and nav.has_any(below))
		if empty:
			edge_dir = Vector3(d)
			return


## Of the candidate cells, the reachable one fewest moves away (ties: window order).
func closest_reachable(cand: Array[Vector3i]) -> Array:
	var best := node
	var best_d := AiNav.FAR + 1
	var best_flat := 1 << 30
	for c: Vector3i in cand:
		var d := moves_to(c)
		var f := nav.flat(c)
		if d < best_d or (d == best_d and f < best_flat):
			best = c
			best_d = d
			best_flat = f
	return [best, best_d < AiNav.FAR]


## What the player does for `option`: a Dictionary AiSteer follows.
func plan(option: int) -> Dictionary:
	var cat := category(option)
	var goal := node
	var offset := Vector3.ZERO
	if cat == CAT_GOTO:
		var k := option - GOTO
		goal = grid_cell(k / SPOTS)
		var spot := k % SPOTS
		var sx: Array[float] = [0.0, 1.0, -1.0, 0.0, 0.0]
		var sz: Array[float] = [0.0, 0.0, 0.0, 1.0, -1.0]
		offset = Vector3(sx[spot] * SPOT_OFF * s, 0.0, sz[spot] * SPOT_OFF * s)
	if goals.has(option):
		goal = goals[option][0]
	if option == CHASE and chase_attack:
		option = ATTACK
		cat = CAT_ATTACK
		goal = goals[ATTACK][0]
	var walk := cat >= CAT_GOTO and option != SUICIDE
	var aim := 0
	if cat == 0:
		aim = 1
	elif cat == CAT_ATTACK:
		aim = 3
	elif cat == CAT_BREAK or cat == CAT_BUILD:
		aim = 2
	var point := Vector3.ZERO
	var target := Vector3i.ZERO
	var press := 0
	if cat == CAT_BREAK:
		target = break_cells[option - BREAK]
		point = _dip(target)
		press = BREAK_PRESS
	elif cat == CAT_BUILD:
		target = build_cells[option - BUILD]
		point = build_points[option - BUILD]
		press = ReplayClip.BIT_FLOOR if option - BUILD < 4 else ReplayClip.BIT_RAMP
	elif cat == CAT_ATTACK:
		press = ReplayClip.BIT_EQUIP_BAT | ReplayClip.BIT_ATTACK
	elif cat == CAT_HEAVY:
		press = ReplayClip.BIT_EQUIP_BAT | ReplayClip.BIT_HEAVY
		aim = 3
	var throw := AiThrow.kind_of(option)
	if throw > 0:
		press = AiThrow.press_of(option)
		walk = false
	var j := ADVANCE.find(option)
	if j >= 0 and adv_act[j] > 0:
		aim = 2
		target = adv_cell[j]
		if adv_act[j] == 1:
			point = _dip(target)
			press = BREAK_PRESS
		else:
			point = Vector3(target)
			press = ReplayClip.BIT_FLOOR
	var n := clampi(option - NUDGE, 0, 17)
	var nudge_dir := n / 2
	var ang := (nudge_dir - 1) * (PI / 4.0)
	var nudge_vec := Vector3(cos(ang) * s, 0.0, sin(ang) * s)
	var nudge := nudge_dir if cat == 1 else -1
	if option == SUICIDE:
		nudge = 1
		nudge_vec = edge_dir
	return {
		"goal": goal,
		"offset": offset,
		"walk": walk,
		"to_goal": nav.distances(goal, false) if walk else {},
		"aim": aim,
		"point": point,
		"press": press,
		"target": target,
		"nudge": nudge,
		"nudge_vec": nudge_vec,
		"jump": cat == 1 and n % 2 == 1,
		"stop_near_opp": option == ATTACK or option == HEAVY,
		"nav": nav,
		"throw": throw,
		"hold": throw_hold,
		"throw_pitch": throw_pitch,
		"throw_at": throw_at,
	}


## Where to aim at a piece in cell c: its centre, half a layer lower for a ramp.
func _dip(c: Vector3i) -> Vector3:
	return Vector3(c) - Vector3(0.0, 0.5 if nav.inside(c) and nav.is_ramp(c) else 0.0, 0.0)
