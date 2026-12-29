class_name MenuKit
extends RefCounted

## The parts the main and pause menus are made of, in the HUD's style
## (HudStyle): labels only. `unit` is how many pixels one design unit is.

const DESIGN_HEIGHT := 720.0
const TEXT_SIZE := 17.0
const SMALL_SIZE := 12.0
const ROW := 44.0
const PAD := 14.0
const FIELD_BG := Color(0.0, 0.0, 0.0, 0.32)
const HOVER_BG := Color(1.0, 1.0, 1.0, 0.08)


static func unit_for(window: Vector2) -> float:
	return maxf(window.y / DESIGN_HEIGHT, 0.5)


static func _box(bg: Color, border: Color, unit: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = bg
	box.border_color = border
	box.set_border_width_all(maxi(1, roundi(unit)))
	box.content_margin_left = PAD * unit
	box.content_margin_right = PAD * unit
	return box


static func button(text: String, unit: float) -> Button:
	var out := Button.new()
	out.text = text
	out.focus_mode = Control.FOCUS_NONE
	out.custom_minimum_size.y = roundf(ROW * unit)
	out.add_theme_font_override("font", HudStyle.font(HudStyle.SEMIBOLD, HudStyle.CAPS_SPACING))
	out.add_theme_font_size_override("font_size", roundi(TEXT_SIZE * unit))
	for state: String in ["font_color", "font_disabled_color"]:
		out.add_theme_color_override(state, HudStyle.TEXT if state == "font_color" else HudStyle.TEXT_DIM)
	for state: String in ["font_hover_color", "font_pressed_color", "font_hover_pressed_color"]:
		out.add_theme_color_override(state, HudStyle.ACCENT)
	var plain := _box(FIELD_BG, HudStyle.PANEL_BORDER, unit)
	var lit := _box(HOVER_BG, HudStyle.ACCENT, unit)
	for state: String in ["normal", "disabled"]:
		out.add_theme_stylebox_override(state, plain)
	for state: String in ["hover", "pressed", "hover_pressed"]:
		out.add_theme_stylebox_override(state, lit)
	return out


static func field(text: String, placeholder: String, unit: float) -> LineEdit:
	var out := LineEdit.new()
	out.text = text
	out.placeholder_text = placeholder
	out.custom_minimum_size.y = roundf(ROW * unit)
	out.context_menu_enabled = false
	out.add_theme_font_override("font", HudStyle.font(HudStyle.SEMIBOLD, 1))
	out.add_theme_font_size_override("font_size", roundi(TEXT_SIZE * unit))
	out.add_theme_color_override("font_color", HudStyle.TEXT)
	out.add_theme_color_override("font_placeholder_color", Color(HudStyle.TEXT, 0.35))
	out.add_theme_color_override("caret_color", HudStyle.ACCENT)
	out.add_theme_color_override("selection_color", Color(HudStyle.ACCENT, 0.35))
	out.add_theme_stylebox_override("normal", _box(FIELD_BG, HudStyle.PANEL_BORDER, unit))
	out.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, HudStyle.ACCENT, unit))
	return out


static func label(text: String, unit: float, color := HudStyle.TEXT_DIM) -> Label:
	var out := HudStyle.caps(roundi(SMALL_SIZE * unit), color)
	out.text = text
	return out


static func slider(from: float, to: float, value: float, unit: float) -> HSlider:
	var out := HSlider.new()
	out.min_value = from
	out.max_value = to
	out.step = 0.05
	out.value = value
	out.focus_mode = Control.FOCUS_NONE
	out.scrollable = false
	out.custom_minimum_size.y = roundf(ROW * 0.6 * unit)
	var track := StyleBoxFlat.new()
	track.bg_color = HudStyle.PANEL_BORDER
	track.content_margin_top = roundf(2.0 * unit)
	var full := track.duplicate() as StyleBoxFlat
	full.bg_color = HudStyle.ACCENT
	out.add_theme_stylebox_override("slider", track)
	out.add_theme_stylebox_override("grabber_area", full)
	out.add_theme_stylebox_override("grabber_area_highlight", full)
	var side := maxi(roundi(12.0 * unit), 4)
	var knob := Image.create(side / 2, side, false, Image.FORMAT_RGBA8)
	knob.fill(HudStyle.TEXT)
	var texture := ImageTexture.create_from_image(knob)
	for icon: String in ["grabber", "grabber_highlight", "grabber_disabled"]:
		out.add_theme_icon_override(icon, texture)
	return out


static func column(width: float, unit: float) -> VBoxContainer:
	var out := VBoxContainer.new()
	out.custom_minimum_size.x = roundf(width * unit)
	out.add_theme_constant_override("separation", roundi(10.0 * unit))
	return out
