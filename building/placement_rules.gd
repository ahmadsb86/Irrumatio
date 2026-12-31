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
## spans y - 1 .. y (its key is its high end).
##
## Seen from above, every square holds one piece at most: nothing goes over or
## under another (column_taken).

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
## Pieces further than this past the end of the ray can neither offer a spot
## nor hide one, so the search never looks at them.
const SEARCH_MARGIN := 2.0
## No point of a piece's surface is further than this from its middle (half a
## ramp's diagonal is 0.87), with a little to spare.
const SURFACE_RADIUS := 0.95
## Building stops this many levels above the spawn floors, and never goes below them.
const BUILD_LEVELS := 4
## floor_on_path: slower than this (m/s) there is no path, and the player must run
## at most this far from where they look (cosine of the angle).
const PATH_MIN_SPEED := 1.0
const PATH_MIN_LOOK := 0.5
const PATH_STEP := 0.05


## The best placement for the ray origin + dir * t (t in 0..max_t), as
## { pos: Vector3, inferred: bool, stacked: bool, dir: Vector3 (ramps only) }, or {}.
## stacked: only a piece above or below refuses it, so it is there to be shown, not built.
## A spot on the crosshair goes before a near miss, and then a free one before a stacked one.
## facing: the grid axis the player faces; ramps always rise that way.
## registry: building_registry (Vector3 -> "floor" / "ramp:x,y,z"), whole-number cells.
## Runs every physics frame with the build tool out, so everything but one quick
## pass over the registry looks only at the pieces near the eye. That pass keeps the
## registry's order, which settles near-miss ties.
static func find_placement(
	kind: String, origin: Vector3, dir: Vector3, max_t: float, facing: Vector3, registry: Dictionary
) -> Dictionary:
	var near_pieces := pieces_near(registry, origin, max_t + SEARCH_MARGIN)
	# The best free spot, then the best stacked one.
	var hit_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var hit_t: Array[float] = [INF, INF]
	var near_pos: Array[Vector3] = [Vector3.ZERO, Vector3.ZERO]
	var near: Array[Vector2] = [Vector2(INF, INF), Vector2(INF, INF)]  # (distance, t)
	var near_start := origin + dir * minf(NEAR_T, max_t)
	var end := origin + dir * max_t
	var blockers := surfaces_along(near_pieces, origin, end)
	for pos: Vector3 in candidates(kind, facing, near_pieces, origin, max_t + SEARCH_MARGIN):
		if registry.has(pos) or not _is_along(kind, pos, origin, end):
			continue  # taken, or neither hit by the ray nor a near miss
		# The cell the camera is in is the player's own spot: building there
		# would trap the player, and the original rules never built there either.
		if cell_box(kind, pos).grow(EPS).has_point(origin):
			continue
		var i := int(column_taken(pos, registry))
		var quad := AimGeometry.surface(kind, pos, facing)
		var t := AimGeometry.ray_hits_quad(quad, origin, dir, max_t)
		if t < hit_t[i] and can_see(origin, origin + dir * t, quad, blockers):
			hit_t[i] = t
			hit_pos[i] = pos
		if hit_t[0] == INF and hit_t[1] == INF and max_t > NEAR_T:
			var d := AimGeometry.segment_quad_distance(quad, near_start, end)
			var along := NEAR_T + d.y * (max_t - NEAR_T)
			var better := d.x < near[i].x - TIE or (d.x < near[i].x + TIE and along < near[i].y)
			if d.x <= SNAP_DISTANCE and better:
				# The point of the surface nearest the aim must be in plain view:
				# no floor tucked behind a ramp or under another piece.
				var seen := AimGeometry.closest_point_on_quad(quad, near_start + (end - near_start) * d.y)
				# Same reach as a crosshair hit: the surface must come within max_t of the eye.
				var in_reach := origin.distance_to(AimGeometry.closest_point_on_quad(quad, origin)) <= max_t
				if in_reach and can_see(origin, seen, quad, blockers):
					near[i] = Vector2(d.x, along)
					near_pos[i] = pos
	# inferred: picked by the near-miss rule (ahead of the crosshair), not hit by it.
	var inferred := hit_t[0] == INF and hit_t[1] == INF
	var stacked := near[0].x == INF if inferred else hit_t[0] == INF
	if inferred and stacked and near[1].x == INF:
		return {}
	var spots := near_pos if inferred else hit_pos
	var best := {"pos": spots[int(stacked)], "inferred": inferred, "stacked": stacked}
	if kind == RAMP:
		best["dir"] = facing
	return best


## The first gap in the floor under the way a player is running, or null: straight on
## from `feet` along `velocity`, at the level they run or hop on, within BUILD_REACH
## of the `eye`. It keeps a held button laying floors in front of someone moving
## too fast to aim at each. Only the connection rules' own spots count.
static func floor_on_path(
	eye: Vector3, feet: Vector3, velocity: Vector3, look: Vector3, registry: Dictionary
) -> Variant:
	var way := Vector3(velocity.x, 0.0, velocity.z)
	if way.length() < PATH_MIN_SPEED or way.normalized().dot(look) < PATH_MIN_LOOK:
		return null
	way = way.normalized()
	var level := floorf(feet.y + PATH_STEP)
	var last := Vector3(roundf(feet.x), level, roundf(feet.z))
	for i in ceili(BUILD_REACH / PATH_STEP):
		var at := feet + way * PATH_STEP * i
		var cell := Vector3(roundf(at.x), level, roundf(at.z))
		if String(registry.get(cell + Vector3.UP, "")).begins_with(RAMP) or registry.get(cell, FLOOR) != FLOOR:
			return null  # up or down a ramp: the way on isn't at this level
		if registry.has(cell):
			last = cell
			continue
		if cell.x != last.x and cell.z != last.z:
			cell.x = last.x  # straight through a corner: a tile beside it comes first
			if registry.has(cell):
				cell = Vector3(roundf(at.x), level, roundf(at.z))
		var quad := AimGeometry.surface(FLOOR, cell, way)
		if eye.distance_to(AimGeometry.closest_point_on_quad(quad, eye)) > BUILD_REACH:
			return null
		return cell if is_allowed(FLOOR, cell, Vector3.ZERO, registry) else null
	return null


## The part of `registry` within `radius` of `at`, in the same order.
static func pieces_near(registry: Dictionary, at: Vector3, radius: float) -> Dictionary:
	var out := {}
	for key: Vector3 in registry:
		if key.distance_to(at) <= radius:
			out[key] = registry[key]
	return out


## The walking surfaces of the pieces close enough to the segment `from`..`to`
## to hide any spot this search could pick (none lies further off it than SNAP_DISTANCE).
static func surfaces_along(pieces: Dictionary, from: Vector3, to: Vector3) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for key: Vector3 in pieces:
		var type := String(pieces[key])
		var kind := type.get_slice(":", 0)
		if _is_along(kind, key, from, to):
			out.append(AimGeometry.surface(kind, key, parse_dir(type.get_slice(":", 1))))
	return out


# False when no point of the piece's surface is within SNAP_DISTANCE of the segment.
static func _is_along(kind: String, pos: Vector3, from: Vector3, to: Vector3) -> bool:
	var middle := pos if kind == FLOOR else pos + Vector3.DOWN * HALF
	var nearest := Geometry3D.get_closest_point_to_segment(middle, from, to)
	return nearest.distance_to(middle) <= SNAP_DISTANCE + SURFACE_RADIUS


## True when none of the `blockers` (surfaces) lies between `eye` and `point` (a
## point on `quad`). The point is moved a little toward the quad's centre first.
static func can_see(
	eye: Vector3, point: Vector3, quad: PackedVector3Array, blockers: Array[PackedVector3Array]
) -> bool:
	var way := point.move_toward(AimGeometry.center(quad), SIGHT_INSET) - eye
	for blocker in blockers:
		if AimGeometry.ray_hits_quad(blocker, eye, way, 1.0 - EPS) != INF:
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
	return out.filter(func(pos: Vector3) -> bool: return in_height_limit(kind, pos))


## True when a piece at `pos` stays between the spawn floors' level and
## BUILD_LEVELS above it. A ramp's key is its high end, so its foot is a level lower.
static func in_height_limit(kind: String, pos: Vector3) -> bool:
	var foot := pos.y - 1.0 if kind == RAMP else pos.y
	return foot >= SeedLayout.LINE_Y - EPS and pos.y <= SeedLayout.LINE_Y + BUILD_LEVELS + EPS


## True when a piece stands in the cell `pos`, or anywhere above or below it.
static func column_taken(pos: Vector3, registry: Dictionary) -> bool:
	for level in BUILD_LEVELS + 1:
		if registry.has(Vector3(pos.x, SeedLayout.LINE_Y + level, pos.z)):
			return true
	return false


## Server-side check: does `pos` attach to an existing piece by the original
## connection rules, with nothing in its cell, above it or below it? `dir` is the ramp direction (ignored for floors).
static func is_allowed(kind: String, pos: Vector3, dir: Vector3, registry: Dictionary) -> bool:
	pos = pos.round()
	if registry.has(pos) or column_taken(pos, registry):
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
