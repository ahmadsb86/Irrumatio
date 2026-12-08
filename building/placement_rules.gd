class_name PlacementRules
extends RefCounted

## Pure build-placement maths, no scene access, so it can be unit tested.
## Runs on the owning peer only (through BuildController); the server still
## does its own reach check on the request.
##
## A piece may only go where one of the ORIGINAL attempt_floor / attempt_ramp
## connections allows it (attached to an existing floor or ramp, never
## floating). Of those spots, the one the aim ray enters first wins.
##
## Grid volumes: a floor keyed (x, y, z) owns the cell above its top surface,
## y .. y + 1. A ramp keyed (x, y, z) spans y - 1 .. y (its key is its high end).
## So a ramp built on a floor shares that floor's cell, as in the original game.

const FLOOR := "floor"
const RAMP := "ramp"
const HALF := 0.5
const AXES: Array[Vector3] = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
const EPS := 0.001


## The closest valid placement the ray segment origin + dir * t (t in 0..max_t)
## passes through, as { pos: Vector3, dir: Vector3 (ramps only) }, or {}.
## facing: the grid axis the player faces; ramps always rise that way.
## registry: building_registry (Vector3 -> "floor" / "ramp:x,y,z").
static func find_placement(
	kind: String, origin: Vector3, dir: Vector3, max_t: float, facing: Vector3, registry: Dictionary
) -> Dictionary:
	var occupied := {}
	for key: Vector3 in registry:
		occupied[key.round()] = true
	var best := {}
	var best_t := INF
	for pos: Vector3 in candidates(kind, facing, registry, origin, max_t + 2.0):
		if occupied.has(pos):
			continue
		var box := cell_box(kind, pos)
		# The cell the camera is in is the player's own spot: building there
		# would trap the player, and the original rules never built there either.
		if box.grow(EPS).has_point(origin):
			continue
		var t := ray_enter(box, origin, dir, max_t)
		if t < best_t:
			best_t = t
			best = {"pos": pos}
			if kind == RAMP:
				best["dir"] = facing
	return best


## Every spot the original connection rules allow next to existing pieces
## within `radius` of `near`. Ramps are only offered facing `facing`.
static func candidates(
	kind: String, facing: Vector3, registry: Dictionary, near: Vector3, radius: float
) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for key: Vector3 in registry:
		if key.distance_to(near) > radius:
			continue
		var p := key.round()
		var data := String(registry[key]).split(":")
		if data[0] == FLOOR:
			if kind == FLOOR:
				for a: Vector3 in AXES:
					out.append(p + a)  # next floor tile at the same height
			else:
				out.append(p + Vector3.UP)  # ramp standing on this floor
				out.append(p + Vector3.UP + facing)  # ramp whose foot is on this floor's edge
		elif data[0] == RAMP and data.size() > 1:
			var e := parse_dir(data[1])
			if kind == FLOOR:
				out.append(p + e)  # floor at the high end
				out.append(p - e + Vector3.DOWN)  # floor at the low end
			elif e.is_equal_approx(facing):
				out.append(p + e + Vector3.UP)  # continue the ramp upward
				out.append(p - e + Vector3.DOWN)  # continue the ramp downward
	return out


## Server-side check: does `pos` attach to an existing piece by the original
## connection rules, with the cell free? `dir` is the ramp direction (ignored for floors).
static func is_allowed(kind: String, pos: Vector3, dir: Vector3, registry: Dictionary) -> bool:
	pos = pos.round()
	if registry.has(pos):
		return false
	if kind == RAMP and not AXES.has(dir.round()):
		return false
	return candidates(kind, dir.round(), registry, pos, 3.0).has(pos)


## The grid cell a piece at `pos` occupies (see the header comment).
static func cell_box(kind: String, pos: Vector3) -> AABB:
	var bottom := pos.y if kind == FLOOR else pos.y - 1.0
	return AABB(Vector3(pos.x - HALF, bottom, pos.z - HALF), Vector3.ONE)


## Distance t at which the ray enters `box` within 0..max_t, or INF if it misses.
static func ray_enter(box: AABB, origin: Vector3, dir: Vector3, max_t: float) -> float:
	var t_min := 0.0
	var t_max := max_t
	for i in 3:
		var o := origin[i]
		var d := dir[i]
		var lo := box.position[i]
		var hi := box.end[i]
		if absf(d) < 1e-6:
			if o < lo or o > hi:
				return INF
			continue
		var t1 := (lo - o) / d
		var t2 := (hi - o) / d
		t_min = maxf(t_min, minf(t1, t2))
		t_max = minf(t_max, maxf(t1, t2))
		if t_min > t_max + EPS:
			return INF
	return t_min


## Snap a horizontal vector to the nearest grid axis (unit length).
static func snap_axis(v: Vector3) -> Vector3:
	v.y = 0
	if abs(v.x) > abs(v.z):
		v.z = 0
	else:
		v.x = 0
	return v.normalized()


## "1,0,0" -> Vector3(1, 0, 0), the registry's ramp direction format.
static func parse_dir(s: String) -> Vector3:
	var parts := s.split(",")
	if parts.size() != 3:
		return Vector3.ZERO
	return Vector3(float(parts[0]), float(parts[1]), float(parts[2]))


## The rotation.y spawn_ramp gives a ramp pointing `dir` (mirrors player.gd).
static func ramp_yaw(dir: Vector3) -> float:
	if dir.x > 0:
		return deg_to_rad(180)
	if dir.z > 0:
		return deg_to_rad(90)
	if dir.z < 0:
		return deg_to_rad(270)
	return 0.0
