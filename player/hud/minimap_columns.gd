class_name MinimapColumns
extends RefCounted

## The minimap's tiles (MinimapTiles), kept up to date piece by piece: a board has hundreds,
## and each build changes one. It hears of the pieces from BuildWorld's own children, which
## come and go with them, and reads the registry for what is there now. Owning peer only;
## it only reads.

## By x, then by z: the tiles on top there.
var strips: Dictionary[float, Dictionary] = {}
var _builds: BuildWorld
var _arena := Rect2()
## Columns that reach past the arena, which widen the view.
var _outside: Dictionary[Vector2, Rect2] = {}
## Columns where a piece came or went since the last catch_up().
var _changed: Dictionary[Vector2, bool] = {}
## Column -> the heights with a piece.
var _heights: Dictionary[Vector2, Array] = {}


## Shows these builds from now on.
func follow(builds: BuildWorld, arena: Rect2) -> void:
	if is_instance_valid(_builds):
		_builds.child_entered_tree.disconnect(_on_piece)
		_builds.child_exiting_tree.disconnect(_on_piece)
	_builds = builds
	_arena = arena
	strips.clear()
	_outside.clear()
	_heights.clear()
	_changed.clear()
	builds.child_entered_tree.connect(_on_piece)
	builds.child_exiting_tree.connect(_on_piece)
	for cell: Vector3 in builds.registry:
		_note(cell)
	catch_up()


## Brings the tiles in line with the builds. Returns the strips (x) that changed.
func catch_up() -> Array[float]:
	var out: Array[float] = []
	for column in _changed:
		_read(column)
		if not out.has(column.x):
			out.append(column.x)
	_changed.clear()
	return out


func strip(x: float) -> Array[MinimapTiles.Tile]:
	var out: Array[MinimapTiles.Tile] = []
	if strips.has(x):
		for found: Array in strips[x].values():
			out.append_array(found)
	return out


func all() -> Array[MinimapTiles.Tile]:
	var out: Array[MinimapTiles.Tile] = []
	for x in strips:
		out.append_array(strip(x))
	return out


## The arena, and every tile past it.
func bounds() -> Rect2:
	var out := _arena
	for column in _outside:
		out = out.merge(_outside[column])
	return out


# Runs as the piece is added or removed, a moment before or after the registry hears of it.
func _on_piece(node: Node) -> void:
	var cell: Variant = BuildWorld.piece_cell(node)
	if cell != null:
		_note(cell as Vector3)


func _note(cell: Vector3) -> void:
	if not MinimapTiles.shows(cell):
		return
	var column := Vector2(cell.x, cell.z)
	_changed[column] = true
	var heights: Array = _heights.get_or_add(column, [])
	if not heights.has(cell.y):
		heights.append(cell.y)


func _read(column: Vector2) -> void:
	var heights: Array = _heights[column]
	var top := -INF
	for y: float in heights.duplicate():
		if not _builds.registry.has(Vector3(column.x, y, column.y)):
			heights.erase(y)
		elif y > top:
			top = y
	if heights.is_empty():
		_heights.erase(column)
		_outside.erase(column)
		if strips.has(column.x):
			strips[column.x].erase(column.y)
			if strips[column.x].is_empty():
				strips.erase(column.x)
		return
	var cell := Vector3(column.x, top, column.y)
	strips.get_or_add(column.x, {})[column.y] = MinimapTiles.of_piece(cell, _builds.registry[cell] as String)
	var square := Rect2(column - MinimapTiles.CELL * 0.5, MinimapTiles.CELL)
	if not _arena.encloses(square):
		_outside[column] = square
