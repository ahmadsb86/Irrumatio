class_name AiObs
extends RefCounted

## What the trained policy sees: an exact copy of rl/obs.py. Builds one
## player's observation from a snapshot Dictionary (AiSenses fills it from the
## game; tools/ai_parity.gd fills it from sim states). Runs on the AI's own
## machine only, never sends or receives RPCs.
##
## Snapshot: {"players": [p0, p1], "pieces": [[x, y, z, kind, rdir], ...],
## "round_frac": float, "last_action": [[5 ints], [5 ints]]}, where each player
## has pos, vel (Array of 3), yaw, pitch, on_floor, grounded, health, quota,
## can_attack, build_equipped, last_ramp, kb_timer, respawn_left, pending.
## kind: 1 floor, 2 ramp; rdir: index into PlacementRules.AXES.
## Player 0 is the host's end; player 1's view is turned a half turn about the
## bridge's centre (see rl/spaces.py), so both attack toward +x.

const KIND_FLOOR := 1
const KIND_RAMP := 2
const HEADS: Array[int] = [9, 2, 4, 11, 7]
const GRID_X := 9
const GRID_Y := 5
const GRID_Z := 5
const GRID_X0 := -3
const GRID_Y0 := -2
const GRID_Z0 := -2
const GRID_CH := 5
const GRID_SIZE := GRID_CH * GRID_X * GRID_Y * GRID_Z
const SELF_SIZE := 22
const OPP_SIZE := 20
const LAST_SIZE := 33
const FLAT_SIZE := SELF_SIZE + OPP_SIZE + 1 + 2 * SeedLayout.LINE_LENGTH + LAST_SIZE
const SIZE := FLAT_SIZE + GRID_SIZE
const LAST_X := SeedLayout.LINE_LENGTH - 1.0
const FEET_DROP := 0.5
const OPP_DIST_CAP := 20.0
const MIN_HORIZ := 1e-3


static func sign_of(me: int) -> float:
	return 1.0 if me == 0 else -1.0


static func mirror_x(x: float, me: int) -> float:
	return x if me == 0 else LAST_X - x


static func vec(a: Array) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


## Godot's round (half away from zero) differs from torch's (half to even)
## only exactly on .5, which positions almost never hit.
static func base_cell(pos: Vector3) -> Vector3i:
	return Vector3i(roundi(pos.x), roundi(pos.y - FEET_DROP), roundi(pos.z))


static func build(snap: Dictionary, me: int) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(SIZE)
	var players: Array = snap["players"]
	var i := _self(out, 0, players[me], me)
	i = _opponent(out, i, players[me], players[1 - me], me)
	out[i] = float(snap["round_frac"])
	i += 1
	i = _bridge(out, i, snap["pieces"], me)
	i = _last(out, i, snap["last_action"][me])
	_grid(out, i, snap["pieces"], vec(players[me]["pos"]), me)
	return out


static func _b(v: Variant) -> float:
	return 1.0 if bool(v) else 0.0


static func _self(out: PackedFloat32Array, i: int, p: Dictionary, me: int) -> int:
	var s := sign_of(me)
	var pos := vec(p["pos"])
	var vel := vec(p["vel"])
	var yaw := float(p["yaw"]) + (0.0 if me == 0 else PI)
	var frac := pos - Vector3(base_cell(pos))
	var values: Array[float] = [
		mirror_x(pos.x, me) / LAST_X,
		(pos.y - SeedLayout.LINE_Y) / 5.0,
		s * pos.z / 3.0,
		s * vel.x / 5.0,
		vel.y / 10.0,
		s * vel.z / 5.0,
		sin(yaw),
		cos(yaw),
		float(p["pitch"]) / (PI / 2.0),
		_b(p["on_floor"]),
		_b(float(p["grounded"]) >= BuildController.GROUND_TIME_TO_BUILD),
		float(p["health"]) / PlayerHealth.MAX_HEALTH,
		float(p["quota"]) / BuildWorld.player_share(),
		_b(p["can_attack"]),
		_b(p["build_equipped"]),
		_b(p["last_ramp"]),
		float(p["kb_timer"]) / PlayerMovement.KNOCKBACK_TIME,
		float(p["respawn_left"]) / PlayerHealth.RESPAWN_DELAY,
		_b(p["pending"]),
		s * frac.x,
		frac.y,
		s * frac.z,
	]
	for v: float in values:
		out[i] = v
		i += 1
	return i


static func _opponent(out: PackedFloat32Array, i: int, p: Dictionary, q: Dictionary, me: int) -> int:
	var d := vec(q["pos"]) - vec(p["pos"])
	var yaw := float(p["yaw"])
	var fwd := Vector2(-sin(yaw), -cos(yaw))
	var right := Vector2(cos(yaw), -sin(yaw))
	var rel_f := d.x * fwd.x + d.z * fwd.y
	var rel_r := d.x * right.x + d.z * right.y
	var horiz := sqrt(rel_f * rel_f + rel_r * rel_r)
	var v := vec(q["vel"])
	var aim := atan2(rel_r, rel_f)
	var pitch_err := atan2(d.y, maxf(horiz, MIN_HORIZ)) - float(p["pitch"])
	var qyaw := float(q["yaw"])
	var g := Vector2(-sin(qyaw), -cos(qyaw))
	var their := atan2(-(g.x * -d.z - g.y * -d.x), g.x * -d.x + g.y * -d.z)
	var values: Array[float] = [
		rel_f / 10.0,
		rel_r / 10.0,
		d.y / 5.0,
		minf(d.length(), OPP_DIST_CAP) / 10.0,
		(v.x * fwd.x + v.z * fwd.y) / 5.0,
		(v.x * right.x + v.z * right.y) / 5.0,
		v.y / 10.0,
		sin(aim),
		cos(aim),
		pitch_err / PI,
		sin(their),
		cos(their),
		float(q["health"]) / PlayerHealth.MAX_HEALTH,
		_b(q["pending"]),
		float(q["kb_timer"]) / PlayerMovement.KNOCKBACK_TIME,
		float(q["quota"]) / BuildWorld.player_share(),
		_b(q["can_attack"]),
		_b(q["build_equipped"]),
		float(q["respawn_left"]) / PlayerHealth.RESPAWN_DELAY,
		mirror_x(vec(q["pos"]).x, me) / LAST_X,
	]
	for value: float in values:
		out[i] = value
		i += 1
	return i


static func _bridge(out: PackedFloat32Array, i: int, pieces: Array, me: int) -> int:
	var n := SeedLayout.LINE_LENGTH
	var line := PackedFloat32Array()
	line.resize(n)
	var extra := PackedFloat32Array()
	extra.resize(n)
	for piece: Array in pieces:
		var x := int(piece[0])
		var y := int(piece[1])
		var z := int(piece[2])
		if x < 0 or x >= n:
			continue
		var on_line := int(piece[3]) == KIND_FLOOR and y == SeedLayout.LINE_Y and z == 0
		if on_line:
			line[x] += 1.0
		elif absi(z) <= 2:
			extra[x] += 1.0
	for k in n:
		var x := k if me == 0 else n - 1 - k
		out[i + k] = minf(line[x], 1.0)
		out[i + n + k] = minf(extra[x] / 3.0, 1.0)
	return i + 2 * n


static func _last(out: PackedFloat32Array, i: int, last: Array) -> int:
	for h in HEADS.size():
		out[i + int(last[h])] = 1.0
		i += HEADS[h]
	return i


static func _grid(out: PackedFloat32Array, i: int, pieces: Array, pos: Vector3, me: int) -> void:
	var s := 1 if me == 0 else -1
	var base := base_cell(pos)
	for piece: Array in pieces:
		var ix := s * (int(piece[0]) - base.x) - GRID_X0
		var iy := int(piece[1]) - base.y - GRID_Y0
		var iz := s * (int(piece[2]) - base.z) - GRID_Z0
		if ix < 0 or ix >= GRID_X or iy < 0 or iy >= GRID_Y or iz < 0 or iz >= GRID_Z:
			continue
		var ch := 0
		if int(piece[3]) == KIND_RAMP:
			var rdir := int(piece[4])
			ch = 1 + (rdir if me == 0 else rdir ^ 1)
		out[i + ((ch * GRID_X + ix) * GRID_Y + iy) * GRID_Z + iz] = 1.0
