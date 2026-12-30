class_name Minimap
extends Control

## Top left: the arena seen from above. Every tile is one of four purples by its
## height (MinimapTiles: dark is low, light is high), whoever built it; the
## teleport connections are thin glowing lines in their team's colour, every
## teleporter, connected or not, is its sign on its tile, and a white arrow is you.
## Mints are orange, framed in their holder's colour, and both flags show where they
## are, on whoever carries them too (carriers are visible to everyone anyway).
## Your own spawn is always on the left. The view covers the whole arena
## and widens when somebody builds past its edges. Owning peer only; it only reads
## BuildWorld and TeleportWorld and never sends RPCs.

const MARGIN := Vector2(16, 14)
const PANEL_SIZE := Vector2(272, 162)
const PADDING := 6.0
## By level, lowest first.
const SHADES: Array[Color] = [
	Color(0.32, 0.16, 0.6), Color(0.5, 0.27, 0.85), Color(0.69, 0.49, 0.97), Color(0.89, 0.81, 1.0)
]
## Empty cells kept around the arena, and around anything built past it.
const EDGE := 1.0
const TILE_GAP := 1.0
const ZOOM_SPEED := 6.0
## Half a beam's width with its halo, in pixels: thin, so many can cross and
## the tiles below stay readable.
const BEAM_REACH := 2.5
const MINT_FRAME := 2.0

## UV.y runs across the beam: 0 is its middle line, 1 and -1 the halo's ends.
const GLOW_SHADER := """
shader_type canvas_item;
render_mode unshaded;
void fragment() {
	float off = abs(UV.y);
	float breath = 0.85 + 0.15 * sin(TIME * 4.0);
	float halo = pow(clamp(1.0 - off, 0.0, 1.0), 1.5) * 0.55 * breath;
	float core = 1.0 - smoothstep(0.15, 0.45, off);
	COLOR = vec4(mix(COLOR.rgb, vec3(1.0), core * 0.3), max(halo, core));
}
"""

## Tiles are drawn in half metres of the board, and this puts them on the panel the way
## _panel_rect does: on whole pixels, with a gap where a cell ends. So while the view widens,
## the card moves them all and none is drawn again.
const TILE_SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform vec2 centre;
uniform vec2 middle;
uniform float scale = 1.0;
uniform float gap = 1.0;
void vertex() {
	vec2 far = scale > 0.0 ? step(0.5, UV) : 1.0 - step(0.5, UV);
	vec2 ends = step(0.5, mod(abs(VERTEX), 2.0)) * far;
	VERTEX = floor(middle + (VERTEX * 0.5 - centre) * scale + 0.5) - ends * gap;
}
"""

static var _glow_material: ShaderMaterial
static var _tile_material: ShaderMaterial

## The part of the board shown, in metres (x, z), and where it is heading.
var view := Rect2()
## Every tile shown.
var tiles: Array[MinimapTiles.Tile]:
	get:
		return _columns.all()
var links: Array[TeleportLink] = []
## Every placed teleporter, connected or not.
var pieces: Array[TeleportPiece] = []
var _target := Rect2()
var _my_team := 0
var _columns := MinimapColumns.new()
var _builds: BuildWorld
var _match: MatchState
var _version := -1
## The panel pixels of every half metre of the board, from _grid_from (in half metres) on.
## While they stay the same, so does everything that lies on the grid, and it isn't drawn again.
var _grid := PackedVector2Array()
var _grid_from := Vector2i.ZERO
## Mint cell -> team, as drawn.
var _mints: Dictionary = {}
var _drawn_scale := 0.0
var _tile_layer: Control
## Canvas items under _tile_layer: one for each strip of tiles with the same x, so that a
## build draws one strip again and not the whole board.
var _strips: Dictionary[float, RID] = {}
var _beam_layer: Control
var _sign_layer: Control
var _mint_layer: Control
var _marks := MinimapMarks.new()


func _init() -> void:
	name = "Minimap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = MARGIN
	size = PANEL_SIZE
	clip_contents = true
	material = HudStyle.glass_material()
	_tile_layer = _layer(Callable())
	_tile_layer.material = tile_material()
	_beam_layer = _layer(_draw_beams)
	_beam_layer.material = glow_material()
	_sign_layer = _layer(_draw_signs)
	_sign_layer.material = MinimapSigns.material()
	_mint_layer = _layer(_draw_mints)
	add_child(_marks)


## Call once per rendered frame with the local player.
func update(player: Player, delta: float) -> void:
	var tree := player.get_tree()
	var team := SeedLayout.team_of(str(player.name).to_int())
	var on_screen := get_global_transform().get_scale().x if is_inside_tree() else 1.0
	if team != _my_team or on_screen != _drawn_scale:
		_my_team = team
		_drawn_scale = on_screen
		_grid.clear()
		_marks.redraw(team)
	_match = MatchState.of(tree)
	var changed := _read_builds(BuildWorld.of(tree))
	var teleports := TeleportWorld.of(tree)
	if not is_same(teleports.live, links):  # TeleportWorld makes a new array on every change
		links = teleports.live
		pieces = teleports.all()
		_redraw_teleports()
	if not view.is_equal_approx(_target):
		var share := 1.0 - exp(-ZOOM_SPEED * delta)
		view = Rect2(view.position.lerp(_target.position, share), view.size.lerp(_target.size, share))
		_fit_grid()
	elif _grid.is_empty():
		_fit_grid()
	for x in changed:
		_draw_strip(x)
	if _mints != _match.mint_owner:
		_mint_layer.queue_redraw()
	_marks.place_flags(self, _match)
	_marks.place_arrow(self, TeleportRules.flat(player.global_position), TeleportRules.flat(-player.global_basis.z))


## Where a board point (x, z) is on the panel. The far team's board is turned half a circle.
func to_panel(point: Vector2) -> Vector2:
	return PANEL_SIZE * 0.5 + (point - view.get_center()) * _pixels_per_metre() * turn()


## The arena with its edge, before anything is built past it.
static func arena() -> Rect2:
	var out := Rect2(TeleportRules.flat(SeedLayout.team_spawn_cell(0)), Vector2.ZERO)
	out = out.expand(TeleportRules.flat(SeedLayout.team_spawn_cell(1)))
	for cell in SeedLayout.mint_cells():
		out = out.expand(TeleportRules.flat(cell))
	return out.grow(0.5)


# Returns the strips (x) that changed.
func _read_builds(builds: BuildWorld) -> Array[float]:
	var changed: Array[float] = []
	if builds == _builds and builds.version == _version:
		return changed
	if builds != _builds:
		_columns.follow(builds, arena())
		_grid.clear()
		for x: float in _strips.keys():
			changed.append(x)
		for x in _columns.strips:
			if not _strips.has(x):
				changed.append(x)
	else:
		changed = _columns.catch_up()
	_builds = builds
	_version = builds.version
	_target = _columns.bounds().grow(EDGE)
	if not view.has_area():
		view = _target
	return changed


# Draws all that lies on the grid again if its lines have moved on the panel.
func _fit_grid() -> void:
	var from := Vector2i((view.position.min(_target.position) * 2.0).floor())
	var to := Vector2i((view.end.max(_target.end) * 2.0).ceil())
	var grid := PackedVector2Array()
	for step in maxi(to.x - from.x, to.y - from.y) + 1:
		grid.append(to_panel(Vector2(from + Vector2i.ONE * step) * 0.5).round())
	if grid == _grid and from == _grid_from:
		return
	_grid = grid
	_grid_from = from
	var clay := tile_material()
	clay.set_shader_parameter("centre", view.get_center())
	clay.set_shader_parameter("middle", PANEL_SIZE * 0.5)
	clay.set_shader_parameter("scale", _pixels_per_metre() * turn())
	clay.set_shader_parameter("gap", TILE_GAP)
	_redraw_teleports()
	_mint_layer.queue_redraw()


func _redraw_teleports() -> void:
	_beam_layer.queue_redraw()
	_sign_layer.queue_redraw()


func _draw() -> void:
	HudStyle.panel_box().draw(get_canvas_item(), Rect2(Vector2.ZERO, size))


func _draw_strip(x: float) -> void:
	var strip := _strips.get(x, RID()) as RID
	if not strip.is_valid():
		strip = RenderingServer.canvas_item_create()
		RenderingServer.canvas_item_set_parent(strip, _tile_layer.get_canvas_item())
		RenderingServer.canvas_item_set_use_parent_material(strip, true)
		# The engine can't tell from the half metres where on the panel they end up.
		RenderingServer.canvas_item_set_custom_rect(strip, true, Rect2(Vector2.ZERO, PANEL_SIZE))
		_strips[x] = strip
	RenderingServer.canvas_item_clear(strip)
	for tile in _columns.strip(x):
		RenderingServer.canvas_item_add_rect(
			strip, Rect2(tile.rect.position * 2.0, tile.rect.size * 2.0), SHADES[tile.level]
		)


func _notification(what: int) -> void:
	if what == NOTIFICATION_PREDELETE:
		for strip: RID in _strips.values():
			RenderingServer.free_rid(strip)


# Whole pixels, with a gap between cells but none between a ramp's two halves. `rect` has its
# sides on half metres.
func _panel_rect(rect: Rect2) -> Rect2:
	var from := Vector2i(rect.position * 2.0)
	var to := Vector2i(rect.end * 2.0)
	var a := Vector2(_grid[from.x - _grid_from.x].x, _grid[from.y - _grid_from.y].y)
	var b := Vector2(_grid[to.x - _grid_from.x].x, _grid[to.y - _grid_from.y].y)
	var out := Rect2(a, b - a).abs()
	# A cell ends in the middle between two whole metres, where the half metres are odd.
	var far := to if _my_team == 0 else from
	if far.x & 1:
		out.size.x = maxf(out.size.x - TILE_GAP, 1.0)
	if far.y & 1:
		out.size.y = maxf(out.size.y - TILE_GAP, 1.0)
	return out


func _draw_beams() -> void:
	for link in links:
		var a := _beam_end(link.a)
		var b := _beam_end(link.b)
		var side := (b - a).normalized().orthogonal() * BEAM_REACH
		var color := MatchView.team_color(link.team(), _my_team)
		_beam_layer.draw_polygon(
			PackedVector2Array([a - side, b - side, b + side, a + side]),
			PackedColorArray([color]),
			PackedVector2Array([Vector2(0, -1), Vector2(1, -1), Vector2(1, 1), Vector2(0, 1)])
		)


## The panel rectangle a teleporter's sign fills: exactly its tile.
func sign_rect(piece: TeleportPiece) -> Rect2:
	return _panel_rect(Rect2(TeleportRules.flat(piece.cell) - Vector2.ONE * 0.5, Vector2.ONE))


# Over the beams, so their ends don't blur the signs.
func _draw_signs() -> void:
	for piece in pieces:
		var color := MatchView.team_color(piece.team(), _my_team)
		MinimapSigns.draw_sign(_sign_layer, sign_rect(piece), piece.kind, color)


# The pixel in the middle of its sign: a beam between two of them stays thin and sharp.
func _beam_end(piece: TeleportPiece) -> Vector2:
	return sign_rect(piece).get_center().floor() + Vector2.ONE * 0.5


func _draw_mints() -> void:
	if _match == null:
		return
	_mints = _match.mint_owner.duplicate()
	for cell: Vector3 in _mints:
		var at := TeleportRules.flat(cell)
		var tile := _panel_rect(Rect2(at - Vector2.ONE * 0.5, Vector2.ONE))
		_mint_layer.draw_rect(tile, CreditsChip.COIN)
		var team: int = _mints[cell]
		if team != MatchRules.NO_TEAM:
			_mint_layer.draw_rect(tile.grow(MINT_FRAME * 0.5), MatchView.team_color(team, _my_team), false, MINT_FRAME)


func _pixels_per_metre() -> float:
	var room := (PANEL_SIZE - Vector2.ONE * PADDING * 2.0) / view.size
	return minf(room.x, room.y)


## 1, or -1 for the far team, whose board is turned half a circle.
func turn() -> float:
	return 1.0 if _my_team == 0 else -1.0


func _layer(draw_it: Callable) -> Control:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	if draw_it.is_valid():
		layer.draw.connect(draw_it)
	add_child(layer)
	return layer


static func tile_material() -> ShaderMaterial:
	if _tile_material == null:
		var shader := Shader.new()
		shader.code = TILE_SHADER
		_tile_material = ShaderMaterial.new()
		_tile_material.shader = shader
	return _tile_material


static func glow_material() -> ShaderMaterial:
	if _glow_material == null:
		var shader := Shader.new()
		shader.code = GLOW_SHADER
		_glow_material = ShaderMaterial.new()
		_glow_material.shader = shader
	return _glow_material
