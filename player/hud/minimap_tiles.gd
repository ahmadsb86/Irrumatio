class_name MinimapTiles
extends RefCounted

## What the minimap draws of the builds: the arena seen from above, as flat
## rectangles with a height level each. Only the topmost piece of a column
## shows; a ramp is two halves, its low end and its high end, so there are never
## more shades than levels. Board units: x is the world's x, y its z. Pure maths,
## no scene access and no networking.

const LEVELS := 4
const CELL := Vector2.ONE


class Tile:
	extends RefCounted
	var rect: Rect2
	var level: int

	func _init(p_rect: Rect2, p_level: int) -> void:
		rect = p_rect
		level = p_level


## 0 on the spawn floors' height, one more per metre. Floors can lie at one
## height more than there are levels: the top two share the last one.
static func level_of(height: float) -> int:
	return clampi(roundi(height - SeedLayout.LINE_Y), 0, LEVELS - 1)


## The mints' own floors are left out: they would look like somebody's builds.
static func shows(cell: Vector3) -> bool:
	return not SeedLayout.mint_cells().has(cell)


## The tiles of a building registry (BuildWorld.registry).
static func from_registry(registry: Dictionary) -> Array[MinimapTiles.Tile]:
	var tops: Dictionary[Vector2, Vector3] = {}
	for cell: Vector3 in registry:
		if not shows(cell):
			continue
		var column := Vector2(cell.x, cell.z)
		if not tops.has(column) or cell.y > tops[column].y:
			tops[column] = cell
	var out: Array[MinimapTiles.Tile] = []
	for column in tops:
		out.append_array(of_piece(tops[column], registry[tops[column]] as String))
	return out


## What one piece looks like from above.
static func of_piece(cell: Vector3, type: String) -> Array[MinimapTiles.Tile]:
	var data := type.split(":")
	var square := Rect2(Vector2(cell.x, cell.z) - CELL * 0.5, CELL)
	if data[0] == PlacementRules.RAMP and data.size() > 1:
		var dir := PlacementRules.parse_dir(data[1])
		var up := Vector2(dir.x, dir.z)
		return [Tile.new(_half(square, -up), level_of(cell.y - 1.0)), Tile.new(_half(square, up), level_of(cell.y))]
	return [Tile.new(square, level_of(cell.y))]


## The rectangle around all of them, empty when there are none.
static func bounds(tiles: Array[MinimapTiles.Tile]) -> Rect2:
	if tiles.is_empty():
		return Rect2()
	var out := tiles[0].rect
	for tile in tiles:
		out = out.merge(tile.rect)
	return out


# The half of `square` on the side `toward` (a unit step along one axis) points to.
static func _half(square: Rect2, toward: Vector2) -> Rect2:
	var half_size := square.size * (Vector2.ONE - toward.abs() * 0.5)
	var middle := square.get_center() + toward * 0.25 * square.size
	return Rect2(middle - half_size * 0.5, half_size)
