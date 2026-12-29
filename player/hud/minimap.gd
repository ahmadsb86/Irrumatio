class_name Minimap
extends Control

## Top left: the arena seen from above. Every tile is one of four purples by its
## height (MinimapTiles: dark is low, light is high), whoever built it; the
## teleport connections glow over them in their team's colour, and a white arrow is you.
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
## Half a beam's width with its halo, and an end point's radius, in pixels.
const BEAM_REACH := 7.0
const NODE_REACH := 9.0
## The arrow, pointing right: tip, back corner, notch, back corner.
const ARROW: Array[Vector2] = [Vector2(6.5, 0), Vector2(-4.5, -4.5), Vector2(-2, 0), Vector2(-4.5, 4.5)]
## A flag's size in pixels; its pole's foot stands on its spot.
const FLAG_SIZE := 15.0
const MINT_FRAME := 2.0
const ARROW_RIM := 1.7
const ARROW_RIM_COLOR := Color(0.05, 0.03, 0.09)

## A capsule: UV is the distance from the beam's middle line (1 = the halo's
## end), COLOR.a how far along the beam. A light runs from end to end.
const GLOW_SHADER := """
shader_type canvas_item;
render_mode unshaded;
void fragment() {
	float off = length(UV);
	float breath = 0.85 + 0.15 * sin(TIME * 4.0);
	float halo = pow(clamp(1.0 - off, 0.0, 1.0), 1.6) * breath;
	float core = 1.0 - smoothstep(0.14, 0.3, off);
	float runner = 1.0 - smoothstep(0.0, 0.12, abs(COLOR.a - fract(TIME * 0.7)));
	vec3 hot = mix(COLOR.rgb, vec3(1.0), clamp(core * 0.65 + runner * 0.5, 0.0, 1.0));
	COLOR = vec4(hot, clamp(halo * (0.95 + 0.8 * runner) + core, 0.0, 1.0));
}
"""

static var _glow_material: ShaderMaterial

## The part of the board shown, in metres (x, z), and where it is heading.
var view := Rect2()
var tiles: Array[MinimapTiles.Tile] = []
var links: Array[TeleportLink] = []
var _target := Rect2()
var _my_team := 0
var _at := Vector2.ZERO
var _facing := Vector2.RIGHT
var _builds: BuildWorld
var _match: MatchState
var _version := -1
var _tile_layer: Control
var _beam_layer: Control
var _arrow_layer: Control


func _init() -> void:
	name = "Minimap"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	position = MARGIN
	size = PANEL_SIZE
	clip_contents = true
	material = HudStyle.glass_material()
	_tile_layer = _layer(_draw_tiles)
	_beam_layer = _layer(_draw_beams)
	_beam_layer.material = _glow()
	_arrow_layer = _layer(_draw_arrow)


## Call once per rendered frame with the local player.
func update(player: Player, delta: float) -> void:
	var tree := player.get_tree()
	_my_team = SeedLayout.team_of(str(player.name).to_int())
	_read_builds(BuildWorld.of(tree))
	var live := TeleportWorld.of(tree).live
	if not is_same(live, links):  # TeleportWorld makes a new array on every change
		links = live
		_beam_layer.queue_redraw()
	if not view.is_equal_approx(_target):
		var share := 1.0 - exp(-ZOOM_SPEED * delta)
		view = Rect2(view.position.lerp(_target.position, share), view.size.lerp(_target.size, share))
		_tile_layer.queue_redraw()
		_beam_layer.queue_redraw()
	_match = MatchState.of(tree)
	_at = TeleportRules.flat(player.global_position)
	_facing = TeleportRules.flat(-player.global_basis.z)
	_arrow_layer.queue_redraw()


## Where a board point (x, z) is on the panel. The far team's board is turned half a circle.
func to_panel(point: Vector2) -> Vector2:
	return PANEL_SIZE * 0.5 + (point - view.get_center()) * _pixels_per_metre() * _turn()


## The arena with its edge, and everything built past it.
static func view_of(all: Array[MinimapTiles.Tile]) -> Rect2:
	var arena := Rect2(TeleportRules.flat(SeedLayout.team_spawn_cell(0)), Vector2.ZERO)
	arena = arena.expand(TeleportRules.flat(SeedLayout.team_spawn_cell(1)))
	for cell in SeedLayout.mint_cells():
		arena = arena.expand(TeleportRules.flat(cell))
	arena = arena.grow(0.5)
	if not all.is_empty():
		arena = arena.merge(MinimapTiles.bounds(all))
	return arena.grow(EDGE)


func _read_builds(builds: BuildWorld) -> void:
	if builds == _builds and builds.version == _version:
		return
	_builds = builds
	_version = builds.version
	tiles = MinimapTiles.from_registry(builds.registry)
	_target = view_of(tiles)
	if not view.has_area():
		view = _target
	_tile_layer.queue_redraw()
	_beam_layer.queue_redraw()


func _draw() -> void:
	HudStyle.panel_box().draw(get_canvas_item(), Rect2(Vector2.ZERO, size))


func _draw_tiles() -> void:
	for tile in tiles:
		_tile_layer.draw_rect(_panel_rect(tile.rect), SHADES[tile.level])


# Whole pixels, with a gap between cells but none between a ramp's two halves.
func _panel_rect(rect: Rect2) -> Rect2:
	var a := to_panel(rect.position).round()
	var b := to_panel(rect.end).round()
	var out := Rect2(a, b - a).abs()
	var far := rect.end if _turn() > 0.0 else rect.position
	for axis in 2:
		if is_zero_approx(fposmod(far[axis] + 0.5, 1.0)):
			out.size[axis] = maxf(out.size[axis] - TILE_GAP, 1.0)
	return out


func _draw_beams() -> void:
	for link in links:
		var color := MatchView.team_color(link.team(), _my_team)
		var a := to_panel(TeleportRules.flat(link.a.cell))
		var b := to_panel(TeleportRules.flat(link.b.cell))
		_draw_glow(a, b, BEAM_REACH, color)
		_draw_glow(a, a, NODE_REACH, color)
		_draw_glow(b, b, NODE_REACH, color)


# A capsule from `a` to `b`: a round end, the length between, a round end.
func _draw_glow(a: Vector2, b: Vector2, reach: float, color: Color) -> void:
	var along := (b - a).normalized() if a != b else Vector2.RIGHT
	var out := along * reach
	var side := along.orthogonal() * reach
	var start := Color(color, 0.0)
	var end := Color(color, 1.0)
	_draw_glow_part(a - out, a, side, Vector2(-1, 0), start, start)
	if a != b:
		_draw_glow_part(a, b, side, Vector2.ZERO, start, end)
	_draw_glow_part(b, b + out, side, Vector2(0, 1), end, end)


# `caps` is the UV's x at `from` and at `to`.
func _draw_glow_part(from: Vector2, to: Vector2, side: Vector2, caps: Vector2, start: Color, end: Color) -> void:
	_beam_layer.draw_polygon(
		PackedVector2Array([from - side, to - side, to + side, from + side]),
		PackedColorArray([start, end, end, start]),
		PackedVector2Array([Vector2(caps.x, -1), Vector2(caps.y, -1), Vector2(caps.y, 1), Vector2(caps.x, 1)])
	)


func _draw_mints() -> void:
	for cell: Vector3 in _match.mint_owner:
		var at := TeleportRules.flat(cell)
		var tile := _panel_rect(Rect2(at - Vector2.ONE * 0.5, Vector2.ONE))
		_arrow_layer.draw_rect(tile, CreditsChip.COIN)
		var team := _match.mint_owner[cell]
		if team != MatchRules.NO_TEAM:
			_arrow_layer.draw_rect(tile.grow(MINT_FRAME * 0.5), MatchView.team_color(team, _my_team), false, MINT_FRAME)


func _draw_flags() -> void:
	for team in MatchRules.TEAMS:
		var at := _match.flag_position[team]
		if _match.flag_state[team] == MatchState.Flag.CARRIED:
			for node: Node in get_tree().get_nodes_in_group("players"):
				if str(node.name).to_int() == _match.flag_carrier[team]:
					at = (node as Node3D).global_position
		var inset := Vector2.ONE * PADDING
		var foot := to_panel(TeleportRules.flat(at)).clamp(inset + Vector2(0, FLAG_SIZE), PANEL_SIZE - inset)
		var origin := foot - Vector2(FlagModel.GLYPH_POLE_FOOT.x, -FlagModel.GLYPH_POLE_FOOT.y) * FLAG_SIZE
		var cloth := PackedVector2Array()
		for point in FlagModel.GLYPH_CLOTH:
			cloth.append(origin + Vector2(point.x, -point.y) * FLAG_SIZE)
		_arrow_layer.draw_colored_polygon(cloth, MatchView.team_color(team, _my_team))
		var top := origin + Vector2(FlagModel.GLYPH_POLE_TOP.x, -FlagModel.GLYPH_POLE_TOP.y) * FLAG_SIZE
		_arrow_layer.draw_line(top, foot, Color.WHITE, 1.5, true)


# Held at the edge while you are off the map.
func _draw_arrow() -> void:
	if _match == null:
		return
	_draw_mints()
	_draw_flags()
	var inset := Vector2.ONE * PADDING
	var at := to_panel(_at).clamp(inset, PANEL_SIZE - inset)
	var place := Transform2D((_facing * _turn()).angle(), at)
	for rim: bool in [true, false]:
		var points := PackedVector2Array()
		for corner in ARROW:
			points.append(place * (corner * (ARROW_RIM if rim else 1.0)))
		_arrow_layer.draw_colored_polygon(points, ARROW_RIM_COLOR if rim else Color.WHITE)


func _pixels_per_metre() -> float:
	var room := (PANEL_SIZE - Vector2.ONE * PADDING * 2.0) / view.size
	return minf(room.x, room.y)


func _turn() -> float:
	return 1.0 if _my_team == 0 else -1.0


func _layer(draw_it: Callable) -> Control:
	var layer := Control.new()
	layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.draw.connect(draw_it)
	add_child(layer)
	return layer


static func _glow() -> ShaderMaterial:
	if _glow_material == null:
		var shader := Shader.new()
		shader.code = GLOW_SHADER
		_glow_material = ShaderMaterial.new()
		_glow_material.shader = shader
	return _glow_material
