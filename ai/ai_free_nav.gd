class_name AiFreeNav
extends RefCounted

## The free bot's walk graph and path to a target cell: a copy of
## sim/cpp/fb/fb_nav.cpp (nodes are floors with no ramp above and ramps,
## edges the steps a body takes without a jump, in a window around the cell
## under the feet). Runs on the AI's own machine only, never sends or
## receives RPCs.

const WX := 9
const WY := 4
const WZ := 6
const NX := 2 * WX + 1
const NY := 2 * WY + 1
const NZ := 2 * WZ + 1
const NW := NX * NY * NZ
const FAR := 255
const STEPS := 40
const G_FLOOR := 1
const G_RAMP0 := 2
const G_RAMPS := 2 | 4 | 8 | 16
const G_ANY := G_FLOOR | G_RAMPS
const G_NODE := 32
const AXES: Array[Vector2i] = [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]

var origin := Vector3i.ZERO
var g := PackedByteArray()
var to_goal := PackedByteArray()
var from_me := PackedByteArray()
var goal := -1
var goal_is_tgt := false


static func wi(x: int, y: int, z: int) -> int:
	return (x * NY + y) * NZ + z


## The cell under the feet (fb_nav.cpp feet_cell).
static func feet_cell(pos: Vector3) -> Vector3i:
	return Vector3i(roundi(pos.x), roundi(pos.y - 0.5), roundi(pos.z))


## pieces: AiSenses.pieces form [x, y, z, kind, rdir, owner, damaged].
func build(pos: Vector3, pieces: Array) -> void:
	var c := feet_cell(pos)
	origin = c - Vector3i(WX, WY, WZ)
	g.resize(NW)
	g.fill(0)
	for pc: Array in pieces:
		var d := Vector3i(int(pc[0]), int(pc[1]), int(pc[2])) - origin
		if d.x < 0 or d.x >= NX or d.y < 0 or d.y >= NY or d.z < 0 or d.z >= NZ:
			continue
		var i := wi(d.x, d.y, d.z)
		g[i] = g[i] | ((G_RAMP0 << int(pc[4])) if int(pc[3]) == AiObs.KIND_RAMP else G_FLOOR)
	for x in NX:
		for y in NY:
			for z in NZ:
				var i := wi(x, y, z)
				var ramp_above := y + 1 < NY and (g[wi(x, y + 1, z)] & G_RAMPS) != 0
				if (g[i] & G_FLOOR) != 0 and not ramp_above:
					g[i] = g[i] | G_NODE


## Window index of a world cell, clamped; [inside, x, y, z].
func index(cell: Vector3i) -> Array:
	var v := cell - origin
	var inside := v.x >= 0 and v.x < NX and v.y >= 0 and v.y < NY and v.z >= 0 and v.z < NZ
	return [inside, clampi(v.x, 0, NX - 1), clampi(v.y, 0, NY - 1), clampi(v.z, 0, NZ - 1)]


## [on a node, x, y, z] for a body at pos.
func node_of(pos: Vector3) -> Array:
	var ix := index(feet_cell(pos))
	var x: int = ix[1]
	var y: int = ix[2]
	var z: int = ix[3]
	var here: bool = ix[0] and (g[wi(x, y, z)] & G_ANY) != 0
	var ramp_up: bool = ix[0] and not here and y + 1 < NY and (g[wi(x, y + 1, z)] & G_RAMPS) != 0
	return [here or ramp_up, x, y + 1 if ramp_up else y, z]


static func _inw(x: int, y: int, z: int) -> bool:
	return x >= 0 and x < NX and y >= 0 and y < NY and z >= 0 and z < NZ


func _add(out: PackedInt32Array, x: int, y: int, z: int, need: int) -> void:
	if _inw(x, y, z) and (g[wi(x, y, z)] & need) != 0:
		out.append(wi(x, y, z))


## Moves out of node u (forward) or into it (backward), as fb_nav.cpp edges().
func edges(u: int, forward: bool) -> PackedInt32Array:
	var out := PackedInt32Array()
	var x := u / (NY * NZ)
	var y := (u / NZ) % NY
	var z := u % NZ
	var fu := g[u]
	if (fu & G_NODE) != 0:
		for a: Vector2i in AXES:
			_add(out, x + a.x, y, z + a.y, G_NODE)
			if forward:
				var side := _inw(x + a.x, y, z + a.y) and (g[wi(x + a.x, y, z + a.y)] & G_ANY) != 0
				if not side:
					_add(out, x + a.x, y - 1, z + a.y, G_NODE)
			else:
				var vx := x - a.x
				var vy := y + 1
				var vz := z - a.y
				var side2 := _inw(vx + a.x, vy, vz + a.y) and (g[wi(vx + a.x, vy, vz + a.y)] & G_ANY) != 0
				if not side2:
					_add(out, vx, vy, vz, G_NODE)
		for k in 4:
			var rk := G_RAMP0 << k
			_add(out, x - AXES[k].x, y, z - AXES[k].y, rk)
			_add(out, x + AXES[k].x, y + 1, z + AXES[k].y, rk)
	for k in 4:
		var rk2 := G_RAMP0 << k
		if (fu & rk2) == 0:
			continue
		var e := AXES[k]
		_add(out, x + e.x, y, z + e.y, G_NODE)
		_add(out, x - e.x, y - 1, z - e.y, G_NODE)
		_add(out, x + e.x, y + 1, z + e.y, rk2)
		_add(out, x - e.x, y - 1, z - e.y, rk2)
	return out


func distances(start: int, forward: bool) -> PackedByteArray:
	var dist := PackedByteArray()
	dist.resize(NW)
	dist.fill(FAR)
	if start < 0:
		return dist
	var queue := PackedInt32Array([start])
	dist[start] = 0
	var head := 0
	while head < queue.size():
		var u := queue[head]
		head += 1
		var d := dist[u]
		if d >= STEPS:
			continue
		for v in edges(u, forward):
			if dist[v] != FAR:
				continue
			dist[v] = d + 1
			queue.append(v)
	return dist


func centre(u: int) -> Vector3:
	var ramp := (g[u] & G_RAMPS) != 0
	return Vector3(u / (NY * NZ) + origin.x, (u / NZ) % NY + origin.y + 0.5 - (0.5 if ramp else 0.0), u % NZ + origin.z)


## fb_nav.cpp nav_plan: the node to walk to and the steps to it.
func plan(pos: Vector3, pieces: Array, has_tgt: bool, tgt: Vector3i) -> void:
	build(pos, pieces)
	var me := node_of(pos)
	from_me = distances(wi(me[1], me[2], me[3]) if me[0] else -1, true)
	goal = -1
	goal_is_tgt = false
	if not has_tgt or not me[0]:
		to_goal = distances(-1, false)
		return
	var ti := index(tgt)
	var t := wi(ti[1], ti[2], ti[3])
	if ti[0] and from_me[t] < FAR:
		goal = t
		goal_is_tgt = true
	else:
		var best := 1e30
		for u in NW:
			if from_me[u] == FAR:
				continue
			var c := Vector3(u / (NY * NZ) + origin.x, (u / NZ) % NY + origin.y, u % NZ + origin.z)
			var d := c.distance_to(Vector3(tgt)) + 0.01 * from_me[u]
			if d < best:
				best = d
				goal = u
	to_goal = distances(goal, false)
