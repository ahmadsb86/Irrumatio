class_name AiFreeSenses
extends RefCounted

## Reads the game into the snapshot AiFreeObs / AiFreePilot expect: AiSenses'
## snapshot plus what the free bot also uses (bat in hand, throw charge, the
## camera, things in flight, points, the game clock). The opponent is a
## remote player: what a client can't see uses a fresh player's values (its
## bat in hand is known: the throw and the respawn reach every peer).
## Runs on the AI's own machine only, never sends or receives RPCs.


static func snapshot(tree: SceneTree, me: Player, other: Player, game: Dictionary) -> Dictionary:
	var snap := AiSenses.snapshot(tree, me, other, 0.0, [0, 0, 0, 0, 0])
	var mine := AiSenses.me_index(me)
	var own: Dictionary = snap["players"][mine]
	var input := me.player_input
	own["has_bat"] = me.has_bat
	own["charge_time"] = float(input.get("_charge_time")) if input != null else -1.0
	var ci: Variant = input.get("_charge_item") if input != null else HeldItems.BAT
	own["charge_item"] = ReplayClip.ITEM_NUMBERS.get(str(ci), 0)
	own["eye"] = AiSenses._v(me.camera.global_position)
	own["bat_fly"] = me.has_node("ThrownBat")
	own["gren_fly"] = me.has_node("ThrownSmoke") or me.has_node("ThrownImpulse")
	own["points"] = me.points
	var opp: Dictionary = snap["players"][1 - mine]
	opp["has_bat"] = other.has_bat if other != null else true
	opp["charge_time"] = -1.0
	opp["charge_item"] = 0
	opp["eye"] = opp["pos"]
	opp["bat_fly"] = other != null and other.has_node("ThrownBat")
	opp["gren_fly"] = other != null and (other.has_node("ThrownSmoke") or other.has_node("ThrownImpulse"))
	opp["points"] = other.points if other != null else 0
	snap["game"] = game
	return snap


## What the bot may choose (fb_obs.cpp masks): [move 4, dx, dz, dy, yaw, pitch, act 9, build 6].
static func masks(snap: Dictionary, p: int, has_tgt: bool) -> Array:
	var me: Dictionary = snap["players"][p]
	var mk: Array = []
	mk.resize(AiFreeObs.MASK_SIZE)
	mk.fill(true)
	var act := 4 + 13 + 11 + 6 + 11 + 9
	var bld := act + 9
	if not has_tgt:
		mk[0] = false
	var stunned := float(me["stun_left"]) > 0.0
	var hstun := stunned and bool(me["stun_heavy"])
	var charging := float(me["charge_time"]) >= 0.0
	var ready := bool(me["can_attack"]) and not hstun
	mk[act + 1] = ready and not charging
	mk[act + 2] = ready and not charging
	mk[act + 4] = bool(me["has_bat"]) and not charging and not hstun
	mk[act + 5] = int(me["smoke_left"]) > 0 and not charging and not hstun
	mk[act + 6] = int(me["smoke_left"]) > 0 and not charging and not hstun
	mk[act + 7] = int(me["impulse_left"]) > 0 and not charging and not hstun
	mk[act + 8] = charging
	var filled := {}
	for pc: Array in snap["pieces"]:
		filled[Vector3i(int(pc[0]), int(pc[1]), int(pc[2]))] = true
	var any_build := false
	for b in 6:
		var t := build_target(me, b)
		var cell: Vector3i = t[0]
		var ok := not filled.has(cell) and int(me["quota"]) >= BuildWorld.build_cost(Vector3(cell))
		mk[bld + b] = ok
		any_build = any_build or ok
	mk[act + 3] = any_build and not stunned and bool(me["on_floor"])
	if not any_build:
		mk[bld] = true
	if float(me["respawn_left"]) > 0.0:
		for i in range(1, 9):
			mk[act + i] = false
		mk[0] = false
		mk[1] = true
		mk[2] = false
		mk[3] = false
	return mk


## [cell, aim point] of a build choice (fb_pilot.cpp build_target): kind * 3 + side.
static func build_target(me: Dictionary, build: int) -> Array:
	var yaw := float(me["yaw"])
	var f := Vector2(-sin(yaw), -cos(yaw))
	var r := Vector2(cos(yaw), -sin(yaw))
	var side := build % 3
	var ramp := build / 3 == 1
	var v := f if side == 0 else (-r if side == 1 else r)
	var d := Vector2i(1 if v.x >= 0.0 else -1, 0) if absf(v.x) >= absf(v.y) else Vector2i(0, 1 if v.y >= 0.0 else -1)
	var c := AiFreeNav.feet_cell(AiFreeObs._v(me["pos"]))
	var cell := Vector3i(c.x + d.x, c.y + (1 if ramp else 0), c.z + d.y)
	var pt := Vector3(cell.x, cell.y - (0.5 if ramp else 0.0), cell.z)
	return [cell, pt]
