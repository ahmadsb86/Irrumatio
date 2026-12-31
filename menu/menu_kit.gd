class_name MenuKit
extends RefCounted

## The parts the main and pause menus are made of, in the HUD's style
## (HudStyle): labels only, in capitals. `unit` is how many pixels one design unit is.

const DESIGN_HEIGHT := 720.0
const TEXT_SIZE := 18.0
const SMALL_SIZE := 14.0
const ROW := 44.0
const PAD := 14.0
## A slider row's name and number, so the sliders line up.
const NAME_WIDTH := 92.0
const NUMBER_WIDTH := 34.0
## Between two buttons on one line.
const GAP := 10.0
const TAB_LINE := 2.0
const SCROLL_BAR := 3.0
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
	out.text = text.to_upper()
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
	out.pressed.connect(GameSound.press)
	out.mouse_entered.connect(_on_hover.bind(out))
	return out


static func _on_hover(button: Button) -> void:
	if not button.disabled:
		GameSound.press("ui_hover")


static func field(text: String, placeholder: String, unit: float) -> LineEdit:
	var out := LineEdit.new()
	out.text = text
	out.placeholder_text = placeholder.to_upper()
	out.custom_minimum_size.y = roundf(ROW * unit)
	out.context_menu_enabled = false
	out.add_theme_font_override("font", HudStyle.font(HudStyle.SEMIBOLD))
	out.add_theme_font_size_override("font_size", roundi(TEXT_SIZE * unit))
	out.add_theme_color_override("font_color", HudStyle.TEXT)
	out.add_theme_color_override("font_placeholder_color", Color(HudStyle.TEXT, 0.35))
	out.add_theme_color_override("caret_color", HudStyle.ACCENT)
	out.add_theme_color_override("selection_color", Color(HudStyle.ACCENT, 0.35))
	out.add_theme_stylebox_override("normal", _box(FIELD_BG, HudStyle.PANEL_BORDER, unit))
	out.add_theme_stylebox_override("focus", _box(Color.TRANSPARENT, HudStyle.ACCENT, unit))
	return out


static func label(text: String, unit: float, color := HudStyle.TEXT_DIM) -> Label:
	var out := HudStyle.small(roundi(SMALL_SIZE * unit), color)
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


## A name, a slider and its number in one line; `changed` is called with the new
## value and returns the number's text.
static func slider_row(
	text: String, slider_node: HSlider, shown: String, unit: float, changed: Callable
) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(12.0 * unit))
	var title := label(text, unit)
	title.custom_minimum_size.x = roundf(NAME_WIDTH * unit)
	row.add_child(title)
	slider_node.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(slider_node)
	var number := label(shown, unit, HudStyle.TEXT)
	number.custom_minimum_size.x = roundf(NUMBER_WIDTH * unit)
	number.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(number)
	slider_node.value_changed.connect(
		func(value: float) -> void:
			number.text = changed.call(value) as String
			GameSound.press("ui_slider")
	)
	return row


## A name and a control beside it, lined up with the sliders.
static func named_row(text: String, control: Control, unit: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(12.0 * unit))
	var title := label(text, unit)
	title.custom_minimum_size.x = roundf(NAME_WIDTH * unit)
	row.add_child(title)
	control.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(control)
	return row


## Two buttons on one line, equally wide.
static func pair(left: Button, right: Button, unit: float) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(GAP * unit))
	for each: Button in [left, right]:
		each.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(each)
	return row


## Names over a thin line, mint under the open one; `picked` is called with the name.
static func tab_bar(names: Array[String], open: String, unit: float, picked: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 0)
	var group := ButtonGroup.new()
	for tab in names:
		var out := button(tab, unit)
		out.toggle_mode = true
		out.button_group = group
		out.button_pressed = tab == open
		out.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		out.add_theme_font_size_override("font_size", roundi(SMALL_SIZE * unit))
		out.add_theme_color_override("font_color", HudStyle.TEXT_DIM)
		for state: String in ["normal", "hover", "pressed", "hover_pressed"]:
			out.add_theme_stylebox_override(state, _tab_line("pressed" in state, unit))
		out.pressed.connect(picked.bind(tab))
		row.add_child(out)
	return row


static func _tab_line(open: bool, unit: float) -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = Color.TRANSPARENT
	box.border_color = HudStyle.ACCENT if open else HudStyle.PANEL_BORDER
	box.border_width_bottom = maxi(1, roundi((TAB_LINE if open else 1.0) * unit))
	return box


## Holds a tab's rows; a thin bar appears when there are more than fit.
static func page(height: float, unit: float) -> ScrollContainer:
	var out := ScrollContainer.new()
	out.custom_minimum_size.y = roundf(height * unit)
	out.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	var bar := out.get_v_scroll_bar()
	var knob := StyleBoxFlat.new()
	knob.bg_color = HudStyle.PANEL_BORDER
	knob.content_margin_left = roundf(SCROLL_BAR * unit)
	var lit := knob.duplicate() as StyleBoxFlat
	lit.bg_color = HudStyle.ACCENT
	bar.add_theme_stylebox_override("scroll", StyleBoxEmpty.new())
	bar.add_theme_stylebox_override("grabber", knob)
	for state: String in ["grabber_highlight", "grabber_pressed"]:
		bar.add_theme_stylebox_override(state, lit)
	return out


static func percent(value: float) -> String:
	return str(roundi(value * 100.0))
