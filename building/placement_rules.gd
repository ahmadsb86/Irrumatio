class_name PlacementRules
extends RefCounted

## Pure build-placement maths, no scene access, so it can be unit tested.
## Runs on the owning peer only (through BuildController); the server still
## does its own reach check on the request.
##
## A piece may only go where one of the ORIGINAL attempt_floor / attempt_ramp
## connections allows it (attached to an existing floor or ramp, never
## floating). Among those spots, aiming works on the piece's visible surface
## (AimGeometry), not on an invisible 1x1x1 cell:
##   1. Crosshair: if the aim ray crosses a spot's surface, the nearest such
##      spot wins. A piece goes exactly where the crosshair is.
##   2. Near miss: otherwise the spot whose surface passes closest to the ray
##      (from NEAR_T on, within SNAP_DISTANCE) wins, nearest along the ray on
##      a tie. This keeps "look ahead, build the floor ahead" working while
##      standing, since the next floor is at your feet, below the crosshair.
## The ray is the build ray, cut short at the first piece it hits.
##
## Grid volumes (for occupancy and the own-cell rule): a floor keyed (x, y, z)
## owns the cell above its top surface, y .. y + 1. A ramp keyed (x, y, z)
## spans y - 1 .. y (its key is its high end). So a ramp built on a floor
## shares that floor's cell, as in the original game.

const FLOOR := "floor"
const RAMP := "ramp"
const HALF := 0.5
const AXES: Array[Vector3] = [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]
const EPS := 0.001
## How far a surface may be from the ray and still be picked on a near miss.
## Just over the eye height above the floor (~0.49), less than a side step
## diagonally down (~0.7), so the floor ahead is reachable but side tiles are not.
const SNAP_DISTANCE := 0.6
## Near misses ignore the first part of the ray, so the tiles beside and
## behind your feet are never picked just for being close to your head.
const NEAR_T := 0.5
## Near-miss distances closer than this count as a tie (then nearest wins).
const TIE := 0.02
## Line-of-sight checks aim this far in from a surface's edge, so a spot is not
## hidden just because its edge touches the piece next to it.
const SIGHT_INSET := 0.05
## How far (metres from the eye) a piece can be built, on the crosshair or
## inferred alike. BuildController sets the build ray to this length.
const BUILD_REACH := 1.5


## The best valid placement for the ray origin + dir * t (t in 0..max_t), as
## { pos: Vector3, inferred: bool, dir: Vector3 (ramps only) }, or {}.
## facing: the grid axis the player faces; ramps always rise that way.
## registry: building_registry (Vector3 -> "floor" / "ramp:x,y,z").
static func find_placement(
	kind: String, origin: Vector3, dir: Vector3, max_t: float, facing: Vector3, registry: Dictionary
) -> Dictionary:
	var occupied := {}
	for key: Vector3 in registry:
		occupied[key.round()] = true
	var hit_pos := Vector3.ZERO
	var hit_t := INF
	var near_pos := Vector3.ZERO
	var near := Vector2(INF, INF)  # (distance, t)
	var near_start := origin + dir * minf(NEAR_T, max_t)
	var end := origin + dir * max_t
	for pos: Vector3 in candidates(kind, facing, registry, origin, max_t + 2.0):
		if occupied.has(pos):
			continue
		# The cell the camera is in is the player's own spot: building there
		# would trap the player, and the original rules never built there either.
		if cell_box(kind, pos).grow(EPS).has_point(origin):
			continue
		var quad := AimGeometry.surface(kind, pos, facing)
		var t := AimGeometry.ray_hits_quad(quad, origin, dir, max_t)
		if t < hit_t and can_see(origin, origin + dir * t, quad, registry):
			hit_t = t
			hit_pos = pos
		if hit_t == INF and max_t > NEAR_T:
			var d := AimGeometry.segment_quad_distance(quad, near_start, end)
			var along := NEAR_T + d.y * (max_t - NEAR_T)
			var better := d.x < near.x - TIE or (d.x < near.x + TIE and along < near.y)
			if d.x <= SNAP_DISTANCE and better:
				# The point of the surface nearest the aim must be in plain view:
				# no floor tucked behind a ramp or under another piece.
				var seen := AimGeometry.closest_point_on_quad(quad, near_start + (end - near_start) * d.y)
				# Same reach as a crosshair hit: the surface must come within max_t of the eye.
				var in_reach := origin.distance_to(AimGeometry.closest_point_on_quad(quad, origin)) <= max_t
				if in_reach and can_see(origin, seen, quad, registry):
					near = Vector2(d.x, along)
					near_pos = pos
	if hit_t == INF and near.x == INF:
		return {}
	# inferred: picked by the near-miss rule (ahead of the crosshair), not hit by it.
	var best := {"pos": hit_pos if hit_t != INF else near_pos, "inferred": hit_t == INF}
	if kind == RAMP:
		best["dir"] = facing
	return best


## True when no existing piece's surface lies between `eye` and `point` (a
## point on `quad`). The point is moved a little toward the quad's centre first.
static func can_see(eye: Vector3, point: Vector3, quad: PackedVector3Array, registry: Dictionary) -> bool:
	var target := point.move_toward(AimGeometry.center(quad), SIGHT_INSET)
	var reach := eye.distance_to(target) + 2.0
	for key: Vector3 in registry:
		if key.distance_to(eye) > reach:
			continue
		var data := String(registry[key]).split(":")
		var e := parse_dir(data[1]) if data.size() > 1 else Vector3.ZERO
		var blocker := AimGeometry.surface(data[0], key.round(), e)
		if AimGeometry.ray_hits_quad(blocker, eye, target - eye, 1.0 - EPS) != INF:
			return false
	return true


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


## True when a ramp at `pos` would sit behind a player standing at `feet` and
## facing `facing` (its centre is behind the feet along the facing axis).
## Not one of the connection rules: BuildController applies it on top of them.
static func ramp_behind(pos: Vector3, feet: Vector3, facing: Vector3) -> bool:
	var offset := pos - feet
	offset.y = 0.0
	return offset.dot(facing) < 0.0


## The grid cell a piece at `pos` occupies (see the header comment).
static func cell_box(kind: String, pos: Vector3) -> AABB:
	var bottom := pos.y if kind == FLOOR else pos.y - 1.0
	return AABB(Vector3(pos.x - HALF, bottom, pos.z - HALF), Vector3.ONE)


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


## The rotation.y spawn_ramp gives a ramp pointing `dir` (mirrors player_build_net.gd).
static func ramp_yaw(dir: Vector3) -> float:
	if dir.x > 0:
		return deg_to_rad(180)
	if dir.z > 0:
		return deg_to_rad(90)
	if dir.z < 0:
		return deg_to_rad(270)
	return 0.0
