class_name ClayFracture
extends RefCounted

## Cuts a tile (1 x 0.1 x 1 m, its top at y = 0) into pieces that fit together like a
## broken plate, all in one mesh. Each corner knows its own piece: CUSTOM0.xyz is the
## piece's middle, CUSTOM0.w a number (0..1) only that piece has. TileDebris flies them.
## Made once for each `kind`, in code, so nothing needs importing.

const KINDS := 3
const PIECES := 13
const HALF := 0.5
const DEPTH := 0.1
## The tile's paler rim starts this far from its middle (models/src/_tile.scad).
const PANEL := 0.4
## How far the pieces' edges are worn off.
const WORN := 0.012
## Pieces nearer the middle are smaller: where it was hit.
const CROWDING := 1.5
const LEAST_APART := 0.17
const TRIES := 60
const TOP := Color("#8478d2")
const RIM := Color("#a59be6")
const UNDER := Color("#5f52a8")
## Fresh clay, where it broke.
const INSIDE := Color("#7a6cca")

static var _made: Dictionary[int, ArrayMesh] = {}


static func mesh_of(kind: int) -> ArrayMesh:
	if not _made.has(kind):
		_made[kind] = _cut(kind)
	return _made[kind]


static func _cut(kind: int) -> ArrayMesh:
	var random := RandomNumberGenerator.new()
	random.seed = 40 + kind
	var seeds := _seeds(random)
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	tool.set_custom_format(0, SurfaceTool.CUSTOM_RGBA_FLOAT)
	for i in seeds.size():
		_add_piece(tool, _cell(seeds, i), (i + 0.5) / seeds.size(), random.randf_range(0.94, 1.04))
	return tool.commit()


static func _seeds(random: RandomNumberGenerator) -> Array[Vector2]:
	var seeds: Array[Vector2] = []
	for i in PIECES:
		for attempt in TRIES:
			var spot := Vector2(random.randf_range(-1.0, 1.0), random.randf_range(-1.0, 1.0))
			spot *= pow(maxf(absf(spot.x), absf(spot.y)), CROWDING - 1.0) * HALF
			var near := false
			for other in seeds:
				near = near or other.distance_to(spot) < LEAST_APART
			if not near:
				seeds.append(spot)
				break
	return seeds


# The part of the tile nearer to seed `i` than to any other.
static func _cell(seeds: Array[Vector2], i: int) -> PackedVector2Array:
	var cell := _square(HALF)
	for j in seeds.size():
		if j == i:
			continue
		var middle := (seeds[i] + seeds[j]) * 0.5
		var away := (seeds[j] - seeds[i]).normalized()
		var kept := PackedVector2Array()
		for k in cell.size():
			var a := cell[k]
			var b := cell[(k + 1) % cell.size()]
			var da := (a - middle).dot(away)
			var db := (b - middle).dot(away)
			if da <= 0.0:
				kept.append(a)
			if da * db < 0.0:
				kept.append(a.lerp(b, da / (da - db)))
		cell = kept
	return cell


static func _add_piece(tool: SurfaceTool, cell: PackedVector2Array, number: float, shade: float) -> void:
	var middle := Vector2.ZERO
	for corner in cell:
		middle += corner / cell.size()
	tool.set_custom(0, Color(middle.x, -DEPTH * 0.5, middle.y, number))
	var worn := PackedVector2Array()
	for corner in cell:
		worn.append(corner.move_toward(middle, WORN * 1.4))
	for part in Geometry2D.intersect_polygons(worn, _square(PANEL)):
		_add_flat(tool, part, 0.0, Vector3.UP, TOP * shade)
	for part in Geometry2D.clip_polygons(worn, _square(PANEL)):
		_add_flat(tool, part, 0.0, Vector3.UP, RIM * shade)
	_add_flat(tool, cell, -DEPTH, Vector3.DOWN, UNDER * shade)
	for i in cell.size():
		var j := (i + 1) % cell.size()
		var out := (cell[i] + cell[j]) * 0.5 - middle
		var outward := Vector3(out.x, 0.0, out.y)
		var outer := _on_rim(cell[i], cell[j])
		_add_band(tool, worn[i], worn[j], 0.0, cell[i], cell[j], -WORN, outward + Vector3.UP * 0.1, RIM * shade)
		var side := (TOP if outer else INSIDE) * shade
		_add_band(tool, cell[i], cell[j], -WORN, cell[i], cell[j], -DEPTH, outward, side)


static func _on_rim(a: Vector2, b: Vector2) -> bool:
	var edge := HALF - 0.001
	return (absf(a.x) > edge and is_equal_approx(a.x, b.x)) or (absf(a.y) > edge and is_equal_approx(a.y, b.y))


static func _add_flat(tool: SurfaceTool, area: PackedVector2Array, y: float, facing: Vector3, color: Color) -> void:
	var corners := Geometry2D.triangulate_polygon(area)
	for i in range(0, corners.size(), 3):
		var a := area[corners[i]]
		var b := area[corners[i + 1]]
		var c := area[corners[i + 2]]
		ClayShapes.add_triangle(
			tool, Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), Vector3(c.x, y, c.y), facing, color.srgb_to_linear()
		)


static func _add_band(
	tool: SurfaceTool,
	a: Vector2,
	b: Vector2,
	high: float,
	c: Vector2,
	d: Vector2,
	low: float,
	outward: Vector3,
	color: Color
) -> void:
	var points: Array[Vector3] = [
		Vector3(a.x, high, a.y), Vector3(b.x, high, b.y), Vector3(c.x, low, c.y), Vector3(d.x, low, d.y)
	]
	ClayShapes.add_triangle(tool, points[0], points[1], points[2], outward, color.srgb_to_linear())
	ClayShapes.add_triangle(tool, points[1], points[3], points[2], outward, color.srgb_to_linear())


static func _square(half: float) -> PackedVector2Array:
	return PackedVector2Array(
		[Vector2(-half, -half), Vector2(half, -half), Vector2(half, half), Vector2(-half, half)]
	)
