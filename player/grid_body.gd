class_name GridBody
extends RefCounted

## Grid movement for one player body, in place of CharacterBody3D.move_and_slide.
## The world is 1 m cells (BuildWorld's registry): a floor is a 0.1 m slab whose
## top is its cell's y; a ramp is a 0.1 m slab rising 45 degrees from y - 1 to y
## toward its high end. The body is a square footprint (HALF_WIDTH) HEIGHT tall.
## Fixed rules, no physics engine, so a compiled sim can copy them exactly:
##   - horizontal motion moves x then z, in substeps of at most MAX_SUBSTEP;
##   - a piece in the way is stepped onto when its top is at most STEP above the
##     feet (ramps always, floors only when grounded), else it is a wall: the body
##     stops flush against its cell face and that axis' velocity is zeroed;
##   - falling lands on the highest top under the footprint; rising stops at the
##     lowest underside above the head; a grounded body snaps down up to SNAP;
##   - walking on a ramp moves at the same speed along the slope (Godot's
##     floor_constant_speed), so horizontal progress shrinks by 1/sqrt(1 + c^2);
##   - the arena's walls (`walls`, off the grid) stop the body from every side.
## Runs wherever PlayerMovement runs (the owning peer). Never networks.

## The collision cylinder's radius, used as a square's half side.
const HALF_WIDTH := 0.2
const HEIGHT := 0.6
## Body origin to feet: the shape's y offset (0.076) plus half its height.
const FEET_BELOW_ORIGIN := 0.3760095
## Vertical thickness of floors and ramps (floor.tscn, Ramp.tscn).
const SLAB := 0.1
const STEP := 0.1
const SNAP := 0.1
## Longest horizontal move per substep: below STEP, so a ramp is walked up even
## at knockback speeds.
const MAX_SUBSTEP := 0.05
## Gap left between the body and a wall it stops against.
const SKIN := 0.0001
## Overlap tolerance: touching is not overlapping.
const EPS := 0.00001
## Ground within this of the feet still counts as under them.
const GROUND_EPS := 0.001
## Godot's wall_min_slide_angle: walking into a wall closer to head-on than this
## stops instead of sliding along it.
const WALL_MIN_SLIDE_TAN := 0.2679492  # tan(15 degrees)

var pos := Vector3.ZERO
var vel := Vector3.ZERO
var on_floor := false
## Boxes that are in no cell: the arena's walls (WallLayout). Empty unless given.
var walls: Array[AABB] = []
## The cell of a piece hit side-on or from below in the last step, or null.
var hit_cell: Variant = null
## The cell of the piece stood on since the last step (the one most under the middle), or
## Vector3.INF in the air and on a wall.
var ground_cell := Vector3.INF

var _reg: Dictionary = {}
var _dirs: Dictionary = {}  # registry value -> ramp direction (parse cache)


## One physics tick: moves pos by vel * delta through the pieces in `registry`.
func step(registry: Dictionary, delta: float) -> void:
	_reg = registry
	hit_cell = null
	var grounded := on_floor
	var px := pos.x
	var pz := pos.z
	var feet := pos.y - FEET_BELOW_ORIGIN
	var mx := vel.x * delta
	var mz := vel.z * delta
	if grounded:
		var k := _slope_factor(px, pz, feet, mx, mz)
		mx *= k
		mz *= k
	var steps := maxi(1, ceili(sqrt(mx * mx + mz * mz) / MAX_SUBSTEP))
	var sx := mx / steps
	var sz := mz / steps
	for i in steps:
		if sx != 0.0:
			var r := _stop_at_walls(px, pz, _move_axis(px, pz, feet, sx, true, grounded), true)
			px = r.x
			feet = r.y
			if r.z > 0.0:
				vel.x = 0.0
				if grounded and absf(sz) < absf(sx) * WALL_MIN_SLIDE_TAN:
					sz = 0.0
					vel.z = 0.0
				sx = 0.0
		if sz != 0.0:
			var r := _stop_at_walls(px, pz, _move_axis(px, pz, feet, sz, false, grounded), false)
			pz = r.x
			feet = r.y
			if r.z > 0.0:
				vel.z = 0.0
				if grounded and absf(sx) < absf(sz) * WALL_MIN_SLIDE_TAN:
					sx = 0.0
					vel.x = 0.0
				sz = 0.0
	feet = _move_vertical(px, pz, feet, vel.y * delta, grounded)
	pos = Vector3(px, feet + FEET_BELOW_ORIGIN, pz)


# Vertical move: land on the highest top under the footprint (snapping down up
# to SNAP if the body was grounded and isn't rising), or stop at an underside.
func _move_vertical(px: float, pz: float, feet: float, dy: float, grounded: bool) -> float:
	on_floor = false
	ground_cell = Vector3.INF
	if dy <= 0.0:
		var reach := dy - (SNAP if grounded else 0.0)
		var ground := _ground(px, pz, feet + reach, feet + GROUND_EPS)
		if ground > -INF:
			on_floor = true
			vel.y = 0.0
			return ground
		return feet + dy
	var head := feet + HEIGHT
	var ceiling := _ceiling(px, pz, head - GROUND_EPS, head + dy)
	if ceiling < INF:
		vel.y = 0.0
		return ceiling - HEIGHT
	return feet + dy


# Moves along x (along_x) or z by `d`. Returns (new coordinate, new feet,
# 1 if blocked else 0).
func _move_axis(px: float, pz: float, feet: float, d: float, along_x: bool, grounded: bool) -> Vector3:
	var nx := px + d if along_x else px
	var nz := pz if along_x else pz + d
	var old := px if along_x else pz
	var moved := nx if along_x else nz
	var blockers := _blockers(px, pz, nx, nz, feet, feet)
	if blockers.is_empty():
		return Vector3(moved, feet, 0.0)
	var top := -INF
	var any_floor := false
	for b: Array in blockers:
		top = maxf(top, b[2])
		any_floor = any_floor or not b[3]
	if top - feet <= STEP and (grounded or not any_floor):
		if _blockers(px, pz, nx, nz, feet, top).is_empty():
			return Vector3(moved, top, 0.0)
	# A wall: stop flush with the nearest blocking cell face, never behind `old`.
	var limit := moved
	for b: Array in blockers:
		var cell: Vector3 = b[0]
		var c := cell.x if along_x else cell.z
		var face := old
		if absf(c - old) >= 0.5 + HALF_WIDTH - EPS:  # not already beside it
			face = c - 0.5 - HALF_WIDTH - SKIN if d > 0.0 else c + 0.5 + HALF_WIDTH + SKIN
		limit = minf(limit, face) if d > 0.0 else maxf(limit, face)
	limit = maxf(limit, old) if d > 0.0 else minf(limit, old)
	hit_cell = blockers[0][0]
	return Vector3(limit, feet, 1.0)


# A move from (px, pz) that _move_axis allowed (`r`, in its format), cut short at a wall.
func _stop_at_walls(px: float, pz: float, r: Vector3, along_x: bool) -> Vector3:
	for box in walls:
		var nx := r.x if along_x else px
		var nz := pz if along_x else r.x
		if r.y >= box.end.y - EPS or r.y + HEIGHT <= box.position.y + EPS or not _is_over(box, nx, nz):
			continue
		if _is_over(box, px, pz):
			continue  # already in it: free to walk out
		var from_low := (px < box.get_center().x) if along_x else (pz < box.get_center().z)
		var low := box.position.x if along_x else box.position.z
		var high := box.end.x if along_x else box.end.z
		r = Vector3(low - HALF_WIDTH - SKIN if from_low else high + HALF_WIDTH + SKIN, r.y, 1.0)
	return r


func _is_over(box: AABB, px: float, pz: float) -> bool:
	var middle := box.get_center()
	return (
		absf(px - middle.x) < box.size.x * 0.5 + HALF_WIDTH - EPS
		and absf(pz - middle.z) < box.size.z * 0.5 + HALF_WIDTH - EPS
	)


# Pieces the body would overlap at (nx, nz) with its feet at new_feet that it
# did not overlap at (px, pz) with its feet at feet (so a body built into a
# piece can walk out). Each is [cell, bottom, top, is_ramp].
func _blockers(px: float, pz: float, nx: float, nz: float, feet: float, new_feet: float) -> Array[Array]:
	var out: Array[Array] = []
	var head := new_feet + HEIGHT
	for cx in range(_cell_min(nx - HALF_WIDTH), _cell_max(nx + HALF_WIDTH) + 1):
		for cz in range(_cell_min(nz - HALF_WIDTH), _cell_max(nz + HALF_WIDTH) + 1):
			for cy in range(floori(new_feet) + 1, ceili(head + 1.0 + SLAB)):
				var cell := Vector3(cx, cy, cz)
				var kind: Variant = _reg.get(cell)
				if kind == null:
					continue
				var span := _span(cell, kind as String, nx, nz)
				if span.y <= new_feet + EPS or span.x >= head - EPS:
					continue
				if _overlaps_box(cell, kind as String, px, pz, feet):
					continue
				out.append([cell, span.x, span.y, span.z > 0.0])
	return out


func _overlaps_box(cell: Vector3, kind: String, px: float, pz: float, feet: float) -> bool:
	if absf(cell.x - px) >= 0.5 + HALF_WIDTH - EPS or absf(cell.z - pz) >= 0.5 + HALF_WIDTH - EPS:
		return false
	var span := _span(cell, kind, px, pz)
	return span.y > feet + EPS and span.x < feet + HEIGHT - EPS


# The highest piece top under the footprint between lo and hi, or -INF. Keeps whose it is.
func _ground(px: float, pz: float, lo: float, hi: float) -> float:
	var best := -INF
	var best_off := INF
	ground_cell = Vector3.INF
	for cx in range(_cell_min(px - HALF_WIDTH), _cell_max(px + HALF_WIDTH) + 1):
		for cz in range(_cell_min(pz - HALF_WIDTH), _cell_max(pz + HALF_WIDTH) + 1):
			for cy in range(ceili(lo), floori(hi + 1.0) + 1):
				var cell := Vector3(cx, cy, cz)
				var kind: Variant = _reg.get(cell)
				if kind == null:
					continue
				var top := _span(cell, kind as String, px, pz).y
				if top < lo or top > hi or top < best:
					continue
				var off := (cx - px) * (cx - px) + (cz - pz) * (cz - pz)
				if top > best or off < best_off:
					best = top
					best_off = off
					ground_cell = cell
	for box in walls:
		if box.end.y >= lo and box.end.y <= hi and box.end.y > best and _is_over(box, px, pz):
			best = box.end.y
			ground_cell = Vector3.INF
	return best


# The lowest piece underside over the footprint between lo and hi, or INF.
func _ceiling(px: float, pz: float, lo: float, hi: float) -> float:
	var best := INF
	for cx in range(_cell_min(px - HALF_WIDTH), _cell_max(px + HALF_WIDTH) + 1):
		for cz in range(_cell_min(pz - HALF_WIDTH), _cell_max(pz + HALF_WIDTH) + 1):
			for cy in range(ceili(lo + SLAB), floori(hi + 1.0 + SLAB) + 1):
				var cell := Vector3(cx, cy, cz)
				var kind: Variant = _reg.get(cell)
				if kind == null:
					continue
				var bottom := _span(cell, kind as String, px, pz).x
				if bottom >= lo and bottom <= hi and bottom < best:
					best = bottom
					hit_cell = cell
	for box in walls:
		if box.position.y >= lo and box.position.y <= hi and _is_over(box, px, pz):
			best = minf(best, box.position.y)
	return best


# Ramp speed: the move keeps its length along the slope of the ramp underfoot
# (none if any floor is underfoot too).
func _slope_factor(px: float, pz: float, feet: float, mx: float, mz: float) -> float:
	var length := sqrt(mx * mx + mz * mz)
	if length == 0.0:
		return 1.0
	var dir := Vector3.ZERO
	for cx in range(_cell_min(px - HALF_WIDTH), _cell_max(px + HALF_WIDTH) + 1):
		for cz in range(_cell_min(pz - HALF_WIDTH), _cell_max(pz + HALF_WIDTH) + 1):
			for cy in range(ceili(feet - GROUND_EPS), floori(feet + GROUND_EPS + 1.0) + 1):
				var cell := Vector3(cx, cy, cz)
				var kind: Variant = _reg.get(cell)
				if kind == null:
					continue
				var span := _span(cell, kind as String, px, pz)
				if absf(span.y - feet) > GROUND_EPS:
					continue
				if span.z == 0.0:
					return 1.0
				if dir == Vector3.ZERO:
					dir = _ramp_dir(kind as String)
	if dir == Vector3.ZERO:
		return 1.0
	var c := (mx * dir.x + mz * dir.z) / length
	return 1.0 / sqrt(1.0 + c * c)


# A piece's (bottom, top, is_ramp) over the part of the footprint at (px, pz)
# inside its cell: a ramp's top is its highest point there, its bottom the
# lowest point of its underside.
func _span(cell: Vector3, kind: String, px: float, pz: float) -> Vector3:
	if not kind.begins_with("ramp"):
		return Vector3(cell.y - SLAB, cell.y, 0.0)
	var dir := _ramp_dir(kind)
	var lo: float
	var hi: float
	if dir.x != 0.0:
		lo = maxf(px - HALF_WIDTH, cell.x - 0.5) - cell.x
		hi = minf(px + HALF_WIDTH, cell.x + 0.5) - cell.x
		if dir.x < 0.0:
			var t := lo
			lo = -hi
			hi = -t
	else:
		lo = maxf(pz - HALF_WIDTH, cell.z - 0.5) - cell.z
		hi = minf(pz + HALF_WIDTH, cell.z + 0.5) - cell.z
		if dir.z < 0.0:
			var t := lo
			lo = -hi
			hi = -t
	return Vector3(cell.y - 0.5 + lo - SLAB, cell.y - 0.5 + hi, 1.0)


func _ramp_dir(kind: String) -> Vector3:
	var dir: Variant = _dirs.get(kind)
	if dir == null:
		dir = PlacementRules.parse_dir(kind.get_slice(":", 1))
		_dirs[kind] = dir
	return dir as Vector3


# Cells span c - 0.5 .. c + 0.5: the first and last cell a coordinate range
# [a, b] reaches into (touching an edge doesn't count).
static func _cell_min(a: float) -> int:
	return floori(a - 0.5 + EPS) + 1


static func _cell_max(b: float) -> int:
	return ceili(b + 0.5 - EPS) - 1
