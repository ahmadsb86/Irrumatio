class_name AiMacroObs
extends RefCounted

## What the macro policy sees: an exact copy of rl/mobs.py. Builds are always
## known in full; the opponent as the bot last saw it (snap["memory"][me],
## AiSight), with how long ago and whether it is in sight now.
## Layout: [FLAT_SIZE | GRID_SIZE | ARENA_SIZE | AiPlan.COUNT]:
##   flat:  itself (AiObs's 22 values + held item, stun, grenades, charging),
##          the opponent as last seen, the round clock, the bridge, the last
##          option's kind;
##   grid:  the 9 x 5 x 5 cells around its feet, 7 channels: floor, a ramp per
##          (mirrored) direction, damaged (one light hit), smoke;
##   arena: every cell of the arena box (any piece), then each column's smoke;
##   mask:  the option mask.
## Runs on the AI's own machine only, never sends or receives RPCs.

const SELF_EXTRA := 9
const OPP_SIZE := 21
const LAST_SIZE := 15  # AiPlan.CATEGORIES.size()
const FLAT_SIZE := AiObs.SELF_SIZE + SELF_EXTRA + OPP_SIZE + 1 + 2 * SeedLayout.LINE_LENGTH + LAST_SIZE
const GRID_CH := 7
const GRID_N := AiObs.GRID_X * AiObs.GRID_Y * AiObs.GRID_Z
const GRID_SIZE := GRID_CH * GRID_N
const ARENA_X0 := -2
const ARENA_X := 28
const ARENA_Z0 := -4
const ARENA_Z := 9
const ARENA_Y0 := -3
const ARENA_Y := 8
const ARENA_CELLS := ARENA_X * ARENA_Z * ARENA_Y
const ARENA_SIZE := ARENA_CELLS + ARENA_X * ARENA_Z
const SIZE := FLAT_SIZE + GRID_SIZE + ARENA_SIZE + AiPlan.COUNT
const AGE_SCALE := 6.0
## Cells a smoke covers around its landing cell, across and up (sim/config.py CLOUD_HALF_CELLS, CLOUD_LAYERS).
const CLOUD_HALF := 0
const CLOUD_LAYERS := 1


static func build(snap: Dictionary, me: int, last_option: int, mask: PackedByteArray) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(SIZE)
	var players: Array = snap["players"]
	var i := AiObs._self(out, 0, players[me], me)
	i = _self_extra(out, i, players[me])
	i = _opponent(out, i, players[me], players[1 - me], snap["memory"][me], me)
	out[i] = float(snap["round_frac"])
	i += 1
	i = AiObs._bridge(out, i, snap["pieces"], me)
	out[i + AiPlan.category(last_option)] = 1.0
	i += LAST_SIZE
	_grid(out, i, snap, AiObs.vec(players[me]["pos"]), me)
	i += GRID_SIZE
	_arena(out, i, snap, me)
	i += ARENA_SIZE
	for k in AiPlan.COUNT:
		out[i + k] = float(mask[k])
	return out


static func _self_extra(out: PackedFloat32Array, i: int, p: Dictionary) -> int:
	out[i + clampi(int(p["item"]), 0, 3)] = 1.0
	var stun := float(p["stun_left"])
	var values: Array[float] = [
		stun / AttackRules.STUN_TIME,
		AiObs._b(stun > 0.0 and bool(p["stun_heavy"])),
		float(p["smoke_left"]) / SmokeThrow.PER_LIFE,
		float(p["impulse_left"]) / ImpulseThrow.PER_LIFE,
		AiObs._b(p["charging"]),
	]
	i += 4
	for v: float in values:
		out[i] = v
		i += 1
	return i


## The opponent `q` as `p` last saw it (mem: AiSight.as_dict); health, quota,
## respawn and stun are known whether in sight or not.
static func _opponent(out: PackedFloat32Array, i: int, p: Dictionary, q: Dictionary, mem: Dictionary, me: int) -> int:
	var mpos := AiObs.vec(mem["pos"])
	var d := mpos - AiObs.vec(p["pos"])
	var yaw := float(p["yaw"])
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	var rel_f := d.x * fwd.x + d.z * fwd.y
	var rel_r := d.x * right.x + d.z * right.y
	var horiz := sqrt(rel_f * rel_f + rel_r * rel_r)
	var v := AiObs.vec(mem["vel"])
	var aim := atan2(rel_r, rel_f)
	var pitch_err := atan2(d.y, maxf(horiz, AiObs.MIN_HORIZ)) - float(p["pitch"])
	var qyaw := float(mem["yaw"])
	var g := Vector2(-sin(qyaw), -cos(qyaw))
	var their := atan2(-(g.x * -d.z - g.y * -d.x), g.x * -d.x + g.y * -d.z)
	var stun := float(q["stun_left"])
	var values: Array[float] = [
		rel_f / 10.0,
		rel_r / 10.0,
		d.y / 5.0,
		minf(d.length(), AiObs.OPP_DIST_CAP) / 10.0,
		(v.x * fwd.x + v.z * fwd.y) / 5.0,
		(v.x * right.x + v.z * right.y) / 5.0,
		v.y / 10.0,
		sin(aim),
		cos(aim),
		pitch_err / PI,
		sin(their),
		cos(their),
		float(q["health"]) / PlayerHealth.MAX_HEALTH,
		AiObs._b(q["pending"]),
		float(q["quota"]) / BuildWorld.player_share(),
		float(q["respawn_left"]) / PlayerHealth.RESPAWN_DELAY,
		AiObs.mirror_x(mpos.x, me) / AiObs.LAST_X,
		AiObs._b(mem["seen"]),
		minf(float(mem["age"]) / AGE_SCALE, 1.0),
		stun / AttackRules.STUN_TIME,
		AiObs._b(stun > 0.0 and bool(q["stun_heavy"])),
	]
	for value: float in values:
		out[i] = value
		i += 1
	return i


static func _in_cloud(c: Vector3i, clouds: Array) -> bool:
	for cl: Array in clouds:
		var dy := c.y - int(cl[1])
		if (
			absi(c.x - int(cl[0])) <= CLOUD_HALF
			and absi(c.z - int(cl[2])) <= CLOUD_HALF
			and dy >= 0
			and dy < CLOUD_LAYERS
		):
			return true
	return false


static func _grid(out: PackedFloat32Array, i: int, snap: Dictionary, pos: Vector3, me: int) -> void:
	var s := 1 if me == 0 else -1
	var base := AiObs.base_cell(pos)
	for piece: Array in snap["pieces"]:
		var ix := s * (int(piece[0]) - base.x) - AiObs.GRID_X0
		var iy := int(piece[1]) - base.y - AiObs.GRID_Y0
		var iz := s * (int(piece[2]) - base.z) - AiObs.GRID_Z0
		if ix < 0 or ix >= AiObs.GRID_X or iy < 0 or iy >= AiObs.GRID_Y or iz < 0 or iz >= AiObs.GRID_Z:
			continue
		var cell := (ix * AiObs.GRID_Y + iy) * AiObs.GRID_Z + iz
		var ch := 0
		if int(piece[3]) == AiObs.KIND_RAMP:
			var rdir := int(piece[4])
			ch = 1 + (rdir if me == 0 else rdir ^ 1)
		out[i + ch * GRID_N + cell] = 1.0
		if piece.size() > 6 and int(piece[6]) != 0:
			out[i + 5 * GRID_N + cell] = 1.0
	var clouds: Array = snap.get("clouds", [])
	if clouds.is_empty():
		return
	for k in GRID_N:
		var ix := k / (AiObs.GRID_Y * AiObs.GRID_Z)
		var iy := (k / AiObs.GRID_Z) % AiObs.GRID_Y
		var iz := k % AiObs.GRID_Z
		var c := base + Vector3i(s * (ix + AiObs.GRID_X0), iy + AiObs.GRID_Y0, s * (iz + AiObs.GRID_Z0))
		if _in_cloud(c, clouds):
			out[i + 6 * GRID_N + k] = 1.0


static func _arena(out: PackedFloat32Array, i: int, snap: Dictionary, me: int) -> void:
	var s := 1 if me == 0 else -1
	var last := SeedLayout.LINE_LENGTH - 1
	for piece: Array in snap["pieces"]:
		var x := int(piece[0]) if me == 0 else last - int(piece[0])
		var ix := x - ARENA_X0
		var iy := int(piece[1]) - ARENA_Y0
		var iz := s * int(piece[2]) - ARENA_Z0
		if ix < 0 or ix >= ARENA_X or iy < 0 or iy >= ARENA_Y or iz < 0 or iz >= ARENA_Z:
			continue
		out[i + (ix * ARENA_Z + iz) * ARENA_Y + iy] = 1.0
	for cl: Array in snap.get("clouds", []):
		var cx := int(cl[0]) if me == 0 else last - int(cl[0])
		var cz := s * int(cl[2])
		for gx in range(cx - CLOUD_HALF, cx + CLOUD_HALF + 1):
			for gz in range(cz - CLOUD_HALF, cz + CLOUD_HALF + 1):
				var ix := gx - ARENA_X0
				var iz := gz - ARENA_Z0
				if ix >= 0 and ix < ARENA_X and iz >= 0 and iz < ARENA_Z:
					out[i + ARENA_CELLS + ix * ARENA_Z + iz] = 1.0
