class_name Hotbar
extends Control

## Item slots at the bottom of the screen: 1 = bat (or fists once it is
## thrown), 2 = build tool, showing the piece it builds. The held slot glows
## and pops; a name toast fades in above the bar on every change. Icons are
## the held bat and the real floor / ramp pieces, rendered once
## (IconRenderer). Owning peer only.

const SLOT_SIZE := Vector2(68, 68)
const ICON_SIZE := 128
const GAP := 10
const SLOT_PADDING := 4.0
const BOTTOM_MARGIN := 34.0
const CAPTION_GAP := 6.0
const NUMBER_INSET := Vector2(6, 2)
const SELECTED_SCALE := 1.12
const IDLE_ALPHA := 0.7
const POP_TIME := 0.16
const TOAST_HOLD := 1.1
const TOAST_FADE := 0.35
const FISTS_TINT := Color(0.25, 0.25, 0.28, 0.85)

const BAT_MODEL := preload("res://Items/BatItem.tscn")
const FLOOR_MODEL := preload("res://floor.tscn")
const RAMP_MODEL := preload("res://Ramp.tscn")

var _slots: Array[PanelContainer] = []
var _icons: Array[TextureRect] = []
var _captions: Array[Label] = []
var _numbers: Array[Label] = []
var _thrown_tag: Label
var _toast: Label
var _toast_tween: Tween
var _bat_icon: Texture2D
var _floor_icon: Texture2D
var _ramp_icon: Texture2D
var _shown_key := ""


func _init() -> void:
	name = "Hotbar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_bat_icon = IconRenderer.render(self, BAT_MODEL, ICON_SIZE, 90.0, -10.0, 1.0, 45.0)
	_floor_icon = IconRenderer.render(self, FLOOR_MODEL, ICON_SIZE, 35.0, -35.0)
	_ramp_icon = IconRenderer.render(self, RAMP_MODEL, ICON_SIZE, 35.0, -25.0)
	for i in 2:
		_add_slot(i)
	_thrown_tag = HudStyle.label(11, HudStyle.DANGER)
	_thrown_tag.text = "THROWN"
	_thrown_tag.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_thrown_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_slots[0].add_child(_thrown_tag)
	_toast = HudStyle.label(18, HudStyle.TEXT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	add_child(_toast)
	resized.connect(_layout)
	_layout()


## Call once per frame with the held item, whether the bat is still in hand
## and the piece the build tool builds.
func update(equipped: String, has_bat: bool, build_kind: String) -> void:
	var selected := 0 if equipped == HeldItems.BAT else 1
	var key := "%s|%s|%s" % [equipped, has_bat, build_kind]
	if key == _shown_key:
		return
	var first := _shown_key.is_empty()
	_shown_key = key
	_icons[0].modulate = Color.WHITE if has_bat else FISTS_TINT
	_thrown_tag.visible = not has_bat
	_captions[0].text = "BAT" if has_bat else "FISTS"
	var is_ramp := build_kind == BuildController.RAMP
	_icons[1].texture = _ramp_icon if is_ramp else _floor_icon
	_captions[1].text = "RAMP" if is_ramp else "FLOOR"
	for i in _slots.size():
		_select(i, i == selected)
	if not first:
		_show_toast(_toast_text(selected, has_bat, is_ramp))


func _add_slot(index: int) -> void:
	var slot := HudStyle.panel()
	slot.add_theme_stylebox_override("panel", _slot_box(HudStyle.PANEL_BORDER))
	slot.custom_minimum_size = SLOT_SIZE
	slot.size = SLOT_SIZE
	add_child(slot)
	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.texture = _bat_icon if index == 0 else _floor_icon
	slot.add_child(icon)
	var number := HudStyle.label(13, HudStyle.ACCENT)
	number.text = str(index + 1)
	add_child(number)  # outside the slot: a container would stretch it over the icon
	var caption := HudStyle.label(11, HudStyle.TEXT_DIM)
	caption.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	caption.size = Vector2(SLOT_SIZE.x, 16)
	add_child(caption)
	_slots.append(slot)
	_icons.append(icon)
	_captions.append(caption)
	_numbers.append(number)


func _layout() -> void:
	var total := SLOT_SIZE.x * _slots.size() + GAP * (_slots.size() - 1)
	var x := (size.x - total) * 0.5
	var y := size.y - BOTTOM_MARGIN - SLOT_SIZE.y
	for i in _slots.size():
		_slots[i].position = Vector2(x, y)
		_slots[i].pivot_offset = SLOT_SIZE * 0.5
		_captions[i].position = Vector2(x, y + SLOT_SIZE.y + CAPTION_GAP)
		_numbers[i].position = Vector2(x + NUMBER_INSET.x, y + NUMBER_INSET.y)
		x += SLOT_SIZE.x + GAP
	_toast.size = Vector2(300, 26)
	_toast.position = Vector2((size.x - _toast.size.x) * 0.5, y - 34.0)


func _select(index: int, on: bool) -> void:
	var slot := _slots[index]
	var border := HudStyle.ACCENT if on else HudStyle.PANEL_BORDER
	var box := _slot_box(border)
	if on:
		box.set_border_width_all(2)
		box.shadow_color = Color(HudStyle.ACCENT, 0.35)
		box.shadow_size = 8
	slot.add_theme_stylebox_override("panel", box)
	_captions[index].add_theme_color_override("font_color", HudStyle.TEXT if on else HudStyle.TEXT_DIM)
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, "scale", Vector2.ONE * (SELECTED_SCALE if on else 1.0), POP_TIME)
	tween.tween_property(slot, "modulate:a", 1.0 if on else IDLE_ALPHA, POP_TIME)


# Slot children fill the panel (it is a container), so small margins place them.
func _slot_box(border: Color) -> StyleBoxFlat:
	var box := HudStyle.panel_box(border)
	box.content_margin_left = SLOT_PADDING
	box.content_margin_right = SLOT_PADDING
	box.content_margin_top = SLOT_PADDING
	box.content_margin_bottom = SLOT_PADDING
	return box


func _toast_text(selected: int, has_bat: bool, is_ramp: bool) -> String:
	if selected == 0:
		return "BAT" if has_bat else "FISTS  ·  bat thrown"
	return "BUILD  ·  %s" % ("RAMP" if is_ramp else "FLOOR")


func _show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(TOAST_HOLD)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, TOAST_FADE)
