class_name AiPlanAdvance
extends RefCounted

## Goals of PUSH (toward their spawn), CHASE (toward the opponent), RETREAT
## (toward my spawn) and AROUND (PUSH along a side lane) for AiPlan: walk to the
## reachable node furthest that way (the frontier); standing on it, break the
## ramp above the next cell or the piece in it (a wall), or build a floor there. An exact copy of
## rl/macro_goals.py `_advance_goals`. Runs on the AI's own machine only, never
## sends or receives RPCs.


static func fill(pl: AiPlan, snap: Dictionary, opp_pos: Vector3, my_pos: Vector3) -> void:
	var to_opp := opp_pos.x - my_pos.x
	var chase_dir := 1 if to_opp > 0.5 else (-1 if to_opp < -0.5 else 0)
	var attack_ok: bool = pl.goals[AiPlan.ATTACK][1]
	pl.chase_attack = attack_ok
	var dirs: Array[int] = [pl.s, chase_dir, -pl.s]
	for j in 3:
		var d := dirs[j]
		var front := _frontier(pl, d)
		var at_front := front == pl.node and pl.on and d != 0
		var act := _act(pl, snap, Vector3i(d, 0, 0)) if at_front else [0, Vector3i.ZERO]
		pl.adv_act[j] = int(act[0])
		pl.adv_cell[j] = act[1]
		var ok := pl.on and d != 0 and (not at_front or int(act[0]) > 0)
		if j == 1:
			ok = ok or attack_ok
		pl.goals[AiPlan.ADVANCE[j]] = [front, ok]
	_around(pl, snap, opp_pos, my_pos)


## AROUND: the furthest reachable node (toward their spawn) in a side lane, z = +-1:
## the one on my side of them, else the other one if only it has nodes. With
## none, build the lane's first floor beside me.
static func _around(pl: AiPlan, snap: Dictionary, opp_pos: Vector3, my_pos: Vector3) -> void:
	var away := -1 if my_pos.z < opp_pos.z - 0.05 else 1
	var lane := -away if _lane_has(pl, -away) and not _lane_has(pl, away) else away
	var front := pl.node
	var step := Vector3i(0, 0, away)
	if _lane_has(pl, lane):
		front = _frontier(pl, pl.s, lane)
		step = Vector3i(pl.s, 0, 0)
	var at_front := front == pl.node and pl.on
	var act := _act(pl, snap, step) if at_front else [0, Vector3i.ZERO]
	pl.adv_act[3] = int(act[0])
	pl.adv_cell[3] = act[1]
	pl.goals[AiPlan.AROUND] = [front, pl.on and (not at_front or int(act[0]) > 0)]


static func _lane_has(pl: AiPlan, lane: int) -> bool:
	for c: Vector3i in pl.from_me:
		if c.z == lane:
			return true
	return false


## The reachable node furthest along world x times d (ties: fewer moves, then
## window order); with lane set, only nodes at z = lane count.
static func _frontier(pl: AiPlan, d: int, lane := 0) -> Vector3i:
	var best := Vector3i.ZERO
	var best_score := -(10 ** 6)
	var best_flat := 1 << 30
	var found := false
	for c: Vector3i in pl.from_me:
		if lane != 0 and c.z != lane:
			continue
		var score := d * (c.x - pl.nav.origin.x) * AiPlan.SPAWN_ROOM - int(pl.from_me[c])
		var f := pl.nav.flat(c)
		if not found or score > best_score or (score == best_score and f < best_flat):
			best = c
			best_score = score
			best_flat = f
			found = true
	return best if found else pl.nav.origin


static func _spawn(c: Vector3i) -> bool:
	return c.y == SeedLayout.LINE_Y and c.z == 0 and (c.x == 0 or c.x == SeedLayout.LINE_LENGTH - 1)


## [act, cell] at the frontier, for the cell one step on: 1 break cell, 2 build a
## floor at cell, 0 nothing.
static func _act(pl: AiPlan, snap: Dictionary, step: Vector3i) -> Array:
	var nav := pl.nav
	var a := pl.node + step
	var a_up := a + AiNav.UP
	var in_arena := a.x >= 0 and a.x < SeedLayout.LINE_LENGTH
	var r := nav.ramp_dir(pl.node)
	var ramp_ok := r < 0 or AiNav.AXES[r] == step
	if not (in_arena and ramp_ok):
		return [0, a]
	var wall := nav.inside(a_up) and nav.is_ramp(a_up) and not _spawn(a_up)
	if wall:
		return [1, a_up]
	var a_in := nav.inside(a)
	if a_in and nav.has_any(a) and not _spawn(a):
		return [1, a]
	var line := a.y == SeedLayout.LINE_Y and a.z == 0
	var quota := int(snap["players"][pl.me]["quota"])
	if a_in and not nav.has_any(a) and (line or BuildWorld.build_cost(Vector3(a)) <= quota):
		return [2, a]
	return [0, a]
