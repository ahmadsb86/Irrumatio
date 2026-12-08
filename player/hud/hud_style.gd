class_name HudStyle
extends RefCounted

## Shared look of the HUD: font, colours, panels and outlined labels, so every
## piece reads as one set. Owning peer only (it only builds Control nodes).

const ACCENT := Color(1.0, 0.78, 0.25)
const TEXT := Color(0.96, 0.96, 0.98)
const TEXT_DIM := Color(0.75, 0.77, 0.82)
const DANGER := Color(1.0, 0.3, 0.25)
const GOOD := Color(0.35, 0.9, 0.45)
const PANEL_BG := Color(0.06, 0.07, 0.1, 0.62)
const PANEL_BORDER := Color(1.0, 1.0, 1.0, 0.12)
const PANEL_RADIUS := 8
const OUTLINE_SIZE := 5
## Condensed system fonts first; the engine's own font when none is installed.
const FONT_NAMES: PackedStringArray = ["Bahnschrift", "Segoe UI", "Arial"]
const FONT_WEIGHT := 600
const HOST_PEER := 1

static var _font: SystemFont


static func font() -> Font:
	if _font == null:
		_font = SystemFont.new()
		_font.font_names = FONT_NAMES
		_font.font_weight = FONT_WEIGHT
	return _font


## A label in the HUD font with a dark outline so it reads on any background.
static func label(font_size: int, color: Color = TEXT) -> Label:
	var l := Label.new()
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	l.add_theme_font_override("font", font())
	l.add_theme_font_size_override("font_size", font_size)
	l.add_theme_color_override("font_color", color)
	l.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0, 0.85))
	l.add_theme_constant_override("outline_size", OUTLINE_SIZE)
	return l


## Rounded, translucent dark box used behind every HUD group.
static func panel_box(border: Color = PANEL_BORDER, bg: Color = PANEL_BG) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(1)
	box.set_corner_radius_all(PANEL_RADIUS)
	box.content_margin_left = 10.0
	box.content_margin_right = 10.0
	box.content_margin_top = 6.0
	box.content_margin_bottom = 6.0
	box.anti_aliasing = true
	return box


static func panel(border: Color = PANEL_BORDER) -> PanelContainer:
	var p := PanelContainer.new()
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.add_theme_stylebox_override("panel", panel_box(border))
	return p


## Short display name for a player node (named after its peer id).
static func player_name(player: Node, me: Node) -> String:
	if player == me:
		return "You"
	var id := str(player.name).to_int()
	if id == HOST_PEER:
		return "Host"
	return "Player %03d" % (id % 1000)
