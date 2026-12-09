class_name AiPlanGoals
extends RefCounted

## Goals of the macro options that have one (AiPlan): walk to their spawn or
## to them, attack, break, build. An exact copy of rl/macro.py `_goals` and
## rl/macro_goals.py. Runs on the AI's own machine only, never sends or
## receives RPCs.


static func fill(pl: AiPlan, snap: Dictionary) -> void:
	var nav := pl.nav
	var opp: Dictionary = snap["players"][1 - pl.me]
	var opp_pos := AiObs.vec(opp["pos"])
	var my_pos := AiObs.vec(snap["players"][pl.me]["pos"])
	# Their spawn: the reachable node furthest along mirrored x (ties: fewer moves, then window order).
	var best := pl.node
	var best_score := -(10 ** 6)
	var best_flat := 1 << 30
	for c: Vector3i in pl.from_me:
		var score := (c.x - nav.origin.x) * pl.s * 64 - int(pl.from_me[c])
		var f := nav.flat(c)
		if score > best_score or (score == best_score and f < best_flat):
			best = c
			best_score = score
			best_flat = f
	pl.goals[AiPlan.GO_SPAWN] = [best, pl.on]
	var on_opp := nav.node_of(opp_pos)
	pl.opp_node = on_opp[0]
	pl.opp_on = on_opp[1]
	var opp_live := not bool(opp["pending"])
	var reach_opp := pl.opp_on and pl.reaches(pl.opp_node)
	pl.goals[AiPlan.GO_OPP] = [pl.opp_node, reach_opp]
	pl.goals[AiPlan.ATTACK] = [pl.opp_node, opp_live and (reach_opp or opp_pos.distance_to(my_pos) < AiPlan.OPP_NEAR)]
	for k: int in [1, 2]:
		var dz := 1 if k == 1 else -1
		var side := pl.opp_node + Vector3i(0, 0, dz * pl.s)
		var ok := nav.inside(side) and pl.opp_on and nav.is_floor(side) and pl.reaches(side) and opp_live
		pl.goals[AiPlan.ATTACK + k] = [side, ok]
	_break_goals(pl, snap, my_pos)
	_build_goals(pl, snap)


static func _breakable(nav: AiNav, c: Vector3i, ok: bool) -> bool:
	var spawn := c.y == SeedLayout.LINE_Y and c.z == 0 and (c.x == 0 or c.x == SeedLayout.LINE_LENGTH - 1)
	return ok and nav.inside(c) and nav.has_any(c) and not spawn


## A reachable node beside a piece (one cell across, a layer up or down at most).
static func _near(pl: AiPlan, c: Vector3i, ok: bool) -> Array:
	if not ok:
		return [pl.node, false]
	var cand: Array[Vector3i] = []
	for dx: int in [-1, 0, 1]:
		for dz: int in [-1, 0, 1]:
			for dy: int in [-1, 0, 1]:
				if dx != 0 or dz != 0:
					var n := c + Vector3i(dx, dy, dz)
					if pl.nav.inside(n) and pl.nav.has_any(n):
						cand.append(n)
	return pl.closest_reachable(cand)


static func _break_goals(pl: AiPlan, snap: Dictionary, my_pos: Vector3) -> void:
	var nav := pl.nav
	var targets: Array = []
	targets.append([pl.opp_node, _breakable(nav, pl.opp_node, pl.opp_on)])
	var found_cell := pl.node
	var found := false
	for k in range(AiPlan.BREAK_SEARCH, 0, -1):
		var c := Vector3i(pl.node.x + k * pl.s, SeedLayout.LINE_Y, 0)
		if nav.inside(c) and _breakable(nav, c, true) and nav.is_floor(c):
			found_cell = c
			found = true
	targets.append([found_cell, found and pl.on])
	# Their nearest build (first in piece order on a tie).
	var theirs := 2 - pl.me
	var near_d := 1e9
	var near_cell := Vector3i.ZERO
	for piece: Array in snap["pieces"]:
		if piece.size() < 6 or int(piece[5]) != theirs:
			continue
		var c := Vector3i(int(piece[0]), int(piece[1]), int(piece[2]))
		var d := (Vector3(c) - my_pos).length()
		if d < near_d:
			near_d = d
			near_cell = c
	targets.append([near_cell, nav.inside(near_cell) and near_d < 1e8])
	pl.break_cells.clear()
	for k in targets.size():
		var c: Vector3i = targets[k][0]
		var ok := _breakable(nav, c, bool(targets[k][1]))
		pl.goals[AiPlan.BREAK + k] = _near(pl, c, ok)
		pl.break_cells.append(c)


static func _build_goals(pl: AiPlan, snap: Dictionary) -> void:
	var nav := pl.nav
	var my := pl.node
	var on_ramp := nav.is_ramp(my) and pl.on
	var e := AiNav.AXES[nav.ramp_dir(my)] if on_ramp else AiNav.AXES[0]
	var quota := int(snap["players"][pl.me]["quota"])
	pl.build_cells.clear()
	pl.build_points.clear()
	for kind: int in [AiObs.KIND_FLOOR, AiObs.KIND_RAMP]:
		for k in AiPlan.DIRS.size():
			var dd: Vector2i = AiPlan.DIRS[k]
			var d := Vector3i(dd.x * pl.s, 0, dd.y * pl.s)
			var along := on_ramp and d == e
			var back := on_ramp and d == -e
			var cell: Vector3i
			var ok: bool
			var point_y: float
			if kind == AiObs.KIND_FLOOR:
				cell = my + d - AiNav.UP if back else my + d
				ok = not on_ramp or along or back
				point_y = 0.0
			else:
				cell = my + d + AiNav.UP
				ok = not on_ramp or along
				point_y = -0.5
			ok = ok and pl.on and nav.inside(cell) and not nav.has_any(cell)
			ok = ok and BuildWorld.build_cost(Vector3(cell)) <= quota
			var idx := (4 if kind == AiObs.KIND_RAMP else 0) + k
			pl.goals[AiPlan.BUILD + idx] = [my, ok]
			pl.build_cells.append(cell)
			pl.build_points.append(Vector3(cell) + Vector3(0.0, point_y, 0.0))
