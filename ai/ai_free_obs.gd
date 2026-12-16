class_name AiFreeObs
extends RefCounted

## The free bot's observation and action masks: a copy of
## sim/cpp/fb/fb_obs.cpp, from an AiFreeSenses snapshot. Mirrored for the
## far side (x -> LAST - x, z -> -z) so both sides play toward +x. The
## opponent comes only from sight memory (snap["memory"]). Runs on the AI's
## own machine only, never sends or receives RPCs.

const FLAT := 72
const LX0 := -4
const LXN := 13
const LY0 := -3
const LYN := 7
const LZ0 := -5
const LZN := 11
const LCELLS := LXN * LYN * LZN
const LCH := 11
const AX0 := -2
const AXN := 28
const AZ0 := -6
const AZN := 13
const ACELLS := AXN * AZN
const ACH := 6
const HEAD_N: Array[int] = [4, 13, 11, 6, 11, 9, 9, 6]
const MASK_SIZE := 69
const LAST := SeedLayout.LINE_LENGTH - 1
const SMOKE_PER_LIFE := 2.0
const IMPULSE_PER_LIFE := 2.0
const MAX_CHARGE_TIME := 1.0
const RESPAWN_DELAY := 3.0
const SHAPE_OFFSET_Y := -0.0760095


static func mirror_x(x: float, p: int) -> float:
	return x if p == 0 else LAST - x


static func _v(a: Variant) -> Vector3:
	return Vector3(float(a[0]), float(a[1]), float(a[2]))


static func flat(snap: Dictionary, p: int, nav: AiFreeNav, pl: Dictionary) -> PackedFloat32Array:
	var q := 1 - p
	var s := 1.0 if p == 0 else -1.0
	var me: Dictionary = snap["players"][p]
	var op: Dictionary = snap["players"][q]
	var pos := _v(me["pos"])
	var vel := _v(me["vel"])
	var yaw := float(me["yaw"])
	var myaw := yaw + (0.0 if p == 0 else PI)
	var o := PackedFloat32Array()
	o.append_array([mirror_x(pos.x, p) / LAST, (pos.y - SeedLayout.LINE_Y) / 5.0, s * pos.z / 5.0])
	o.append_array([s * vel.x / 8.0, vel.y / 8.0, s * vel.z / 8.0, sin(myaw), cos(myaw), float(me["pitch"])])
	o.append_array([float(me["health"]) / PlayerHealth.MAX_HEALTH, float(me["stun_left"]), float(me["stun_heavy"])])
	for k in 4:
		o.append(1.0 if int(me["item"]) == k else 0.0)
	o.append_array(
		[float(me["has_bat"]), int(me["smoke_left"]) / SMOKE_PER_LIFE, int(me["impulse_left"]) / IMPULSE_PER_LIFE]
	)
	var ct := float(me["charge_time"])
	var charging := ct >= 0.0
	o.append_array([1.0 if charging else 0.0, ct / MAX_CHARGE_TIME if charging else 0.0])
	for k in 4:
		o.append(1.0 if charging and int(me["charge_item"]) == k else 0.0)
	var share := float(BuildWorld.player_share())
	o.append_array([int(me["quota"]) / share, int(op["quota"]) / share, float(me["on_floor"])])
	o.append_array([clampf(float(me["grounded"]), 0.0, 1.0), float(me["can_attack"])])
	o.append_array([float(me["respawn_left"]) / RESPAWN_DELAY, float(me["pending"])])
	o.append(1.0 if float(me["kb_timer"]) > 0.0 else 0.0)
	# My plan.
	var c := AiFreeNav.feet_cell(pos)
	var has_tgt: bool = pl["has_tgt"]
	var tgt: Vector3i = pl["tgt"]
	o.append(1.0 if has_tgt else 0.0)
	o.append(s * (tgt.x - c.x) / 8.0 if has_tgt else 0.0)
	o.append((tgt.y - c.y) / 4.0 if has_tgt else 0.0)
	o.append(s * (tgt.z - c.z) / 8.0 if has_tgt else 0.0)
	o.append(1.0 if nav.goal_is_tgt else 0.0)
	# The opponent as remembered.
	var mem: Dictionary = snap["memory"][p]
	var opos := _v(mem["pos"])
	var ovel := _v(mem["vel"])
	o.append_array([1.0 if bool(mem["seen"]) else 0.0, clampf(float(mem["age"]) / 5.0, 0.0, 2.0)])
	var d := opos - pos
	var fx := -sin(yaw)
	var fz := -cos(yaw)
	var rx := cos(yaw)
	var rz := -sin(yaw)
	o.append_array([(d.x * fx + d.z * fz) / 10.0, (d.x * rx + d.z * rz) / 10.0, d.y / 5.0, d.length() / 20.0])
	var eye := _v(me["eye"])
	var t := Vector3(opos.x - eye.x, opos.y + SHAPE_OFFSET_Y - eye.y, opos.z - eye.z)
	var want_yaw := atan2(-t.x, -t.z)
	var h := sqrt(t.x * t.x + t.z * t.z)
	var want_pitch := atan2(t.y, maxf(h, 1e-4))
	var ey := AiSteer.wrap_angle(want_yaw - yaw)
	o.append_array([sin(ey), cos(ey), want_pitch - float(me["pitch"])])
	var oyaw := AiSteer.wrap_angle(float(mem["yaw"]) - yaw)
	o.append_array([sin(oyaw), cos(oyaw), (ovel.x * fx + ovel.z * fz) / 8.0, (ovel.x * rx + ovel.z * rz) / 8.0])
	o.append_array([ovel.y / 8.0, mirror_x(opos.x, p) / LAST, (opos.y - SeedLayout.LINE_Y) / 5.0, s * opos.z / 5.0])
	o.append_array([float(op["health"]) / PlayerHealth.MAX_HEALTH, float(op["respawn_left"]) / RESPAWN_DELAY])
	o.append_array([float(op["stun_left"]), float(op["has_bat"])])
	# Score and time.
	var game: Dictionary = snap["game"]
	var target := float(game["target_points"])
	o.append_array([int(me["points"]) / target, int(op["points"]) / target, target / 7.0])
	o.append(float(game["ticks"]) / (float(game["max_seconds"]) * Engine.physics_ticks_per_second))
	o.append_array([float(me["bat_fly"]), float(op["bat_fly"]), float(op["gren_fly"])])
	while o.size() < FLAT:
		o.append(0.0)
	return o


static func _lidx(c: Vector3i, w: Vector3i, s: int) -> int:
	var lx := s * (w.x - c.x) - LX0
	var ly := (w.y - c.y) - LY0
	var lz := s * (w.z - c.z) - LZ0
	if lx < 0 or lx >= LXN or ly < 0 or ly >= LYN or lz < 0 or lz >= LZN:
		return -1
	return (lx * LYN + ly) * LZN + lz


## The local grid as the indices of its non-zero entries and their values.
static func local(snap: Dictionary, p: int, nav: AiFreeNav) -> Dictionary:
	var s := 1 if p == 0 else -1
	var me: Dictionary = snap["players"][p]
	var c := AiFreeNav.feet_cell(_v(me["pos"]))
	var g := {}
	for pc: Array in snap["pieces"]:
		var k := _lidx(c, Vector3i(int(pc[0]), int(pc[1]), int(pc[2])), s)
		if k < 0:
			continue
		var rdir := int(pc[4]) if p == 0 else int(pc[4]) ^ 1
		g[(0 if int(pc[3]) == AiObs.KIND_FLOOR else 1 + rdir) * LCELLS + k] = 1
		if int(pc[5]) == p + 1:
			g[5 * LCELLS + k] = 1
		if int(pc[5]) == 2 - p:
			g[6 * LCELLS + k] = 1
		if int(pc[6]) != 0:
			g[7 * LCELLS + k] = 1
	for cl: Array in snap["clouds"]:
		var k2 := _lidx(c, Vector3i(int(cl[0]), int(cl[1]), int(cl[2])), s)
		if k2 >= 0:
			g[8 * LCELLS + k2] = 1
	for u in AiFreeNav.NW:
		if nav.from_me[u] == AiFreeNav.FAR:
			continue
		var w := Vector3i(u / (AiFreeNav.NY * AiFreeNav.NZ), (u / AiFreeNav.NZ) % AiFreeNav.NY, u % AiFreeNav.NZ)
		var k3 := _lidx(c, w + nav.origin, s)
		if k3 >= 0:
			g[9 * LCELLS + k3] = 1
	var mem: Dictionary = snap["memory"][p]
	var k4 := _lidx(c, AiFreeNav.feet_cell(_v(mem["pos"])), s)
	if k4 >= 0:
		g[10 * LCELLS + k4] = 2 if bool(mem["seen"]) else 1
	return g


## The arena columns as {index: value}.
static func arena(snap: Dictionary, p: int) -> Dictionary:
	var s := 1.0 if p == 0 else -1.0
	var a := {}
	for pc: Array in snap["pieces"]:
		var k := _col(float(pc[0]), float(pc[2]), p, s)
		if k < 0:
			continue
		var mine := int(pc[5]) == p + 1
		var hgt := clampi((int(pc[1]) - SeedLayout.LINE_Y + 4) * 16, 1, 255)
		var ch := 0 if mine else 1
		a[ch * ACELLS + k] = maxi(int(a.get(ch * ACELLS + k, 0)), hgt)
		a[(2 if mine else 3) * ACELLS + k] = 1
	var me: Dictionary = snap["players"][p]
	var k2 := _col(float(me["pos"][0]), float(me["pos"][2]), p, s)
	if k2 >= 0:
		a[4 * ACELLS + k2] = 1
	var mem: Dictionary = snap["memory"][p]
	var k3 := _col(float(mem["pos"][0]), float(mem["pos"][2]), p, s)
	if k3 >= 0:
		a[5 * ACELLS + k3] = 2 if bool(mem["seen"]) else 1
	return a


static func _col(wx: float, wz: float, p: int, s: float) -> int:
	var x := roundi(mirror_x(wx, p)) - AX0
	var z := roundi(s * wz) - AZ0
	if x < 0 or x >= AXN or z < 0 or z >= AZN:
		return -1
	return x * AZN + z
