class_name Hotbar
extends Control

## Item slots at the bottom of the screen: 1 = bat (or fists once it is
## thrown), 2 = build tool, showing the piece it builds. Flat slots with grey
## silhouette icons (the held bat and the real floor / ramp pieces, rendered
## once by IconRenderer); the held slot lifts and turns mint, and a small
## label above the bar names it on every change. Owning peer only.

const SLOT_SIZE := Vector2(104, 58)
const ICON_SIZE := 128
const ICON_RECT := Rect2(22, 3, 62, 46)
const GAP := 6
const BOTTOM_MARGIN := 22.0
const LIFT := 5.0
const ANIM_TIME := 0.14
const IDLE_ALPHA := 0.6
const TOAST_HOLD := 1.1
const TOAST_FADE := 0.35
const FISTS_TINT := Color(1.0, 1.0, 1.0, 0.25)
const SELECTED_BG := Color(0.45, 0.88, 0.72, 0.16)
const TOP_LINE := 2

const BAT_MODEL := preload("res://Items/BatItem.tscn")
const FLOOR_MODEL := preload("res://floor.tscn")
const RAMP_MODEL := preload("res://Ramp.tscn")

var _slots: Array[Panel] = []
var _icons: Array[TextureRect] = []
var _names: Array[Label] = []
var _thrown_tag: Label
var _toast: Label
var _toast_tween: Tween
var _bat_icon: Texture2D
var _floor_icon: Texture2D
var _ramp_icon: Texture2D
var _selected := -1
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
	_thrown_tag = HudStyle.caps(9, HudStyle.DANGER)
	_thrown_tag.text = "THROWN"
	_thrown_tag.position = Vector2(SLOT_SIZE.x - 54, 4)
	_slots[0].add_child(_thrown_tag)
	_toast = HudStyle.caps(12, HudStyle.TEXT)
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
	_names[0].text = "BAT" if has_bat else "FISTS"
	var is_ramp := build_kind == BuildController.RAMP
	_icons[1].texture = _ramp_icon if is_ramp else _floor_icon
	_names[1].text = "RAMP" if is_ramp else "FLOOR"
	if selected != _selected:
		_selected = selected
		for i in _slots.size():
			_select(i, i == selected)
	if not first:
		_show_toast(_toast_text(selected, has_bat, is_ramp))


func _add_slot(index: int) -> void:
	var slot := Panel.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.size = SLOT_SIZE
	slot.add_theme_stylebox_override("panel", _slot_box(false))
	add_child(slot)
	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.material = HudStyle.icon_material()
	icon.position = ICON_RECT.position
	icon.size = ICON_RECT.size
	icon.texture = _bat_icon if index == 0 else _floor_icon
	slot.add_child(icon)
	var number := HudStyle.label(11, HudStyle.TEXT_DIM, HudStyle.SEMIBOLD)
	number.text = str(index + 1)
	number.position = Vector2(7, 3)
	slot.add_child(number)
	var item_name := HudStyle.caps(9)
	item_name.position = Vector2(7, SLOT_SIZE.y - 16)
	slot.add_child(item_name)
	_slots.append(slot)
	_icons.append(icon)
	_names.append(item_name)


func _layout() -> void:
	var total := SLOT_SIZE.x * _slots.size() + GAP * (_slots.size() - 1)
	var x := (size.x - total) * 0.5
	for i in _slots.size():
		_slots[i].position = Vector2(x, _slot_y(i == _selected))
		x += SLOT_SIZE.x + GAP
	_toast.size = Vector2(300, 18)
	_toast.position = Vector2((size.x - _toast.size.x) * 0.5, _slot_y(false) - 30.0)


func _slot_y(selected: bool) -> float:
	return size.y - BOTTOM_MARGIN - SLOT_SIZE.y - (LIFT if selected else 0.0)


func _select(index: int, on: bool) -> void:
	var slot := _slots[index]
	slot.add_theme_stylebox_override("panel", _slot_box(on))
	_names[index].add_theme_color_override("font_color", HudStyle.ACCENT if on else HudStyle.TEXT_DIM)
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, "position:y", _slot_y(on), ANIM_TIME)
	tween.tween_property(slot, "modulate:a", 1.0 if on else IDLE_ALPHA, ANIM_TIME)


func _slot_box(on: bool) -> StyleBoxFlat:
	var box := HudStyle.panel_box(HudStyle.ACCENT if on else HudStyle.PANEL_BORDER)
	if on:
		box.bg_color = SELECTED_BG
		box.border_width_top = TOP_LINE
	return box


func _toast_text(selected: int, has_bat: bool, is_ramp: bool) -> String:
	if selected == 0:
		return "BAT" if has_bat else "FISTS  ·  BAT THROWN"
	return "BUILD  ·  %s" % ("RAMP" if is_ramp else "FLOOR")


func _show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(TOAST_HOLD)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, TOAST_FADE)
