class_name Minimap
extends Control

## Top left: the arena seen from above. Every tile is one of four purples by its
## height (MinimapTiles: dark is low, light is high), whoever built it, and tiles side by
## side at one height are one shape; the
## teleport connections are thin glowing lines in their team's colour, every
## teleporter, connected or not, is its sign on its tile, and a white arrow is you. The one in
## your hand shows fainter where it would go now, with the connections it would make (TeleportAim).
## Both flags show where they are, on whoever carries them too (carriers are visible to
## everyone anyway). Your own spawn is always at the bottom, so ahead is up. The view covers the whole arena
## and widens when somebody builds past its edges; zoomed in (Settings.map_zoom) it is a part
## of that around you. Settings.map_size enlarges all of it. Owning peer only; it only reads
## BuildWorld and TeleportWorld and never sends RPCs.

const MARGIN := Vector2(16, 14)
## Upright, like the long arena on it.
const PANEL_SIZE := Vector2(230, 620)
const PADDING := 6.0
## Inside the padding.
const ROOM := PANEL_SIZE - Vector2(PADDING, PADDING) * 2.0
## The same along the board's x and z: its x runs up the panel.
const BOARD_ROOM := Vector2(ROOM.y, ROOM.x)
## By level, lowest first: each looks as much brighter than the last as the second does than
## the first (15.4 in CIELAB lightness; equal steps in the numbers here look far from equal).
const SHADES: Array[Color] = [
	Color(0.32, 0.16, 0.6), Color(0.5, 0.27, 0.85), Color(0.69, 0.43, 1.0), Color(0.83, 0.65, 1.0)
]
## Empty cells kept around the arena, and around anything built past it.
const EDGE := 1.0
const ANYWHERE := Rect2(-100000, -100000, 200000, 200000)
const ZOOM_SPEED := 6.0
## Half a beam's width with its halo, in pixels: thin, so many can cross and
## the tiles below stay readable.
const BEAM_REACH := 3.5
## How strongly a teleporter not yet placed shows.
const PLAN_ALPHA := 0.6

## UV.y runs across the beam: 0 is its middle line, 1 and -1 the halo's ends.
const GLOW_SHADER := """
shader_type canvas_item;
render_mode unshaded;
void fragment() {
	float off = abs(UV.y);
	float breath = 0.85 + 0.15 * sin(TIME * 4.0);
	float halo = pow(clamp(1.0 - off, 0.0, 1.0), 1.5) * 0.55 * breath;
	float core = 1.0 - smoothstep(0.15, 0.45, off);
	COLOR = vec4(mix(COLOR.rgb, vec3(1.0), core * 0.3), max(halo, core) * COLOR.a);
}
"""

## Tiles are drawn in half metres of the board, and this puts them where _board_point does: on
## the screen's whole pixels, so neighbours share an edge. So while the view widens, the card
## moves them all and none is drawn again.
const TILE_SHADER := """
shader_type canvas_item;
render_mode unshaded;
uniform float scale = 1.0;
uniform float on_screen = 1.0;
void vertex() {
	VERTEX = floor(vec2(VERTEX.y, -VERTEX.x) * 0.5 * scale * on_screen + 0.5) / on_screen;
}
"""

static var _glow_material: ShaderMaterial
static var _tile_material: ShaderMaterial

## The board with all that is built, in metres (x, z): what shows when not zoomed in.
var view := Rect2()
## Every tile shown.
var tiles: Array[MinimapTiles.Tile]:
	get:
		return _columns.all()
var links: Array[TeleportLink] = []
## Every placed teleporter, connected or not.
var pieces: Array[TeleportPiece] = []
## The teleporter in hand where it would go now, or null, and what it would connect to.
var plan: TeleportPiece
var plan_links: Array[TeleportLink] = []
## Where `view` is heading.
var _target := Rect2()
## The board point in the middle of the panel, and the scale.
var _centre := Vector2.ZERO
var _pixels_per_metre := 0.0
var _my_team := 0
var _columns := MinimapColumns.new()
var _builds: BuildWorld
var _match: MatchState
var _version := -1
## Screen pixels for each of the panel's own.
var _drawn_scale := 1.0
## Holds all that lies on the board, whose origin is its own. Following you only moves it, so
## nothing on it is drawn again.
var _board := Node2D.new()
var _tile_layer: Node2D
## Canvas items under _tile_layer: one for each strip of tiles with the same x, so that a
## build draws one strip again and not the whole board.
var _strips: Dictionary[float, RID] = {}
var _beam_layer: Node2D
var _sign_layer: Node2D
var _marks := MinimapMarks.new()


func _init() -> void:
	name = "Minimap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = MARGIN
	size = PANEL_SIZE
	material = HudStyle.glass_material()
	var frame := Control.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.position = Vector2.ONE * PADDING
	frame.size = ROOM
	frame.clip_contents = true
	add_child(frame)
	frame.add_child(_board)
	_tile_layer = _layer(Callable())
	_tile_layer.material = tile_material()
	_beam_layer = _layer(_draw_beams)
	_beam_layer.material = glow_material()
	_sign_layer = _layer(_draw_signs)
	_sign_layer.material = MinimapSigns.material()
	add_child(_marks)


## Call once per rendered frame with the local player.
func update(player: Player, delta: float) -> void:
	var tree := player.get_tree()
	var team := SeedLayout.team_of(str(player.name).to_int())
	if not is_equal_approx(scale.x, Settings.map_size):
		scale = Vector2.ONE * Settings.map_size
	var on_screen := get_global_transform().get_scale().x if is_inside_tree() else 1.0
	if team != _my_team or on_screen != _drawn_scale:
		_my_team = team
		_drawn_scale = on_screen
		_pixels_per_metre = 0.0
		_marks.redraw(team)
	_match = MatchState.of(tree)
	var changed := _read_builds(BuildWorld.of(tree))
	var teleports := TeleportWorld.of(tree)
	if not is_same(teleports.live, links):  # TeleportWorld makes a new array on every change
		links = teleports.live
		pieces = teleports.all()
		_redraw_teleports()
	if player.teleport_aim and not is_same(player.teleport_aim.plan_links, plan_links):  # new on every change too
		plan = player.teleport_aim.plan
		plan_links = player.teleport_aim.plan_links
		_redraw_teleports()
	if not view.is_equal_approx(_target):
		var share := 1.0 - exp(-ZOOM_SPEED * delta)
		view = Rect2(view.position.lerp(_target.position, share), view.size.lerp(_target.size, share))
	_fit_scale()
	var at := TeleportRules.flat(player.global_position)
	_follow(at)
	for x in changed:
		_draw_strip(x)
	_marks.place_flags(self, _match)
	_marks.place_arrow(self, at, TeleportRules.flat(-player.global_basis.z))


## Where a board point (x, z) is on the panel. The far team's board is turned half a circle.
func to_panel(point: Vector2) -> Vector2:
	return PANEL_SIZE * 0.5 + turned(point - _centre) * _pixels_per_metre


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


# Teleporters are drawn again only when the scale changes; the card does the tiles.
func _fit_scale() -> void:
	var shown := view.size / Settings.map_zoom
	var fitting := minf(BOARD_ROOM.x / shown.x, BOARD_ROOM.y / shown.y)
	if is_equal_approx(fitting, _pixels_per_metre):
		return
	_pixels_per_metre = fitting
	var clay := tile_material()
	clay.set_shader_parameter("scale", fitting * turn())
	clay.set_shader_parameter("on_screen", _drawn_scale)
	_redraw_teleports()


# Puts `at` in the middle, or as near to it as shows no more emptiness past the edges.
func _follow(at: Vector2) -> void:
	var middle := view.get_center()
	var reach := ((view.size - BOARD_ROOM / _pixels_per_metre) * 0.5).max(Vector2.ZERO)
	_centre = at.clamp(middle - reach, middle + reach)
	var spot := ROOM * 0.5 - _board_point(_centre)
	if not spot.is_equal_approx(_board.position):
		_board.position = spot


# Where a board point (x, z) is on _board, on a whole pixel of the screen.
func _board_point(point: Vector2) -> Vector2:
	var pixels := turned(point) * _pixels_per_metre * _drawn_scale
	return (pixels + Vector2.ONE * 0.5).floor() / _drawn_scale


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
		# The engine can't tell from the half metres where they end up, so it never skips them.
		RenderingServer.canvas_item_set_custom_rect(strip, true, ANYWHERE)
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


func _draw_beams() -> void:
	for link in links:
		_draw_beam(link, 1.0)
	for link in plan_links:
		_draw_beam(link, PLAN_ALPHA)


func _draw_beam(link: TeleportLink, alpha: float) -> void:
	var a := _beam_end(link.a)
	var b := _beam_end(link.b)
	var side := (b - a).normalized().orthogonal() * BEAM_REACH
	var color := Color(MatchView.team_color(link.team(), _my_team), alpha)
	_beam_layer.draw_polygon(
		PackedVector2Array([a - side, b - side, b + side, a + side]),
		PackedColorArray([color]),
		PackedVector2Array([Vector2(0, -1), Vector2(1, -1), Vector2(1, 1), Vector2(0, 1)])
	)


## The rectangle a teleporter's sign fills on the board: exactly its tile.
func sign_rect(piece: TeleportPiece) -> Rect2:
	var middle := TeleportRules.flat(piece.cell)
	var corner := _board_point(middle - Vector2.ONE * 0.5)
	return Rect2(corner, _board_point(middle + Vector2.ONE * 0.5) - corner).abs()


# Over the beams, so their ends don't blur the signs.
func _draw_signs() -> void:
	for piece in pieces:
		var color := MatchView.team_color(piece.team(), _my_team)
		MinimapSigns.draw_sign(_sign_layer, sign_rect(piece), piece.kind, color)
	if plan:
		var faint := Color(MatchView.team_color(plan.team(), _my_team), PLAN_ALPHA)
		MinimapSigns.draw_sign(_sign_layer, sign_rect(plan), plan.kind, faint)


# The pixel in the middle of its sign: a beam between two of them stays thin and sharp.
func _beam_end(piece: TeleportPiece) -> Vector2:
	return ((sign_rect(piece).get_center() * _drawn_scale).floor() + Vector2.ONE * 0.5) / _drawn_scale


## A way on the board (x, z) as a way on the panel: +x is up for the host's team.
func turned(way: Vector2) -> Vector2:
	return Vector2(way.y, -way.x) * turn()


## 1, or -1 for the far team, whose board is turned half a circle.
func turn() -> float:
	return 1.0 if _my_team == 0 else -1.0


func _layer(draw_it: Callable) -> Node2D:
	var layer := Node2D.new()
	if draw_it.is_valid():
		layer.draw.connect(draw_it)
	_board.add_child(layer)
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
