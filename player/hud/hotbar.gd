class_name Hotbar
extends Control

## Item slots at the bottom of the screen: 1 = bat (or fists once it is
## thrown), 2 = build tool, 3 = smoke grenades, 4 = impulse grenades (with
## how many are left).
## Flat slots with grey silhouette icons of the held
## models (rendered once by IconRenderer); the held slot lifts and turns mint,
## and a small label above the bar names it on every change. Owning peer only.

const SLOT_SIZE := Vector2(104, 58)
const ICON_SIZE := 128
const ICON_RECT := Rect2(22, 3, 62, 46)
## The build tool is drawn smaller than the bat, so it doesn't read as long.
const BUILD_ICON_RECT := Rect2(29, 8, 48, 36)
## The grenade is small and round: drawn smaller still.
const SMOKE_ICON_RECT := Rect2(34, 10, 38, 32)
const SLOT_NAMES: Array[String] = ["BAT", "BUILD", "SMOKE", "IMPULSE"]
## SLOT_NAMES.size(), as a constant for layouts beside the bar.
const SLOT_COUNT := 4
## Slots that show a count of grenades left.
const SMOKE_SLOT := 2
const IMPULSE_SLOT := 3
const GAP := 6
const BOTTOM_MARGIN := 22.0
const LIFT := 5.0
const ANIM_TIME := 0.14
const IDLE_ALPHA := 0.6
const TOAST_HOLD := 1.1
const TOAST_FADE := 0.35
const FISTS_TINT := Color(1.0, 1.0, 1.0, 0.25)
const TOP_LINE := 2

const BAT_MODEL := preload("res://Items/BatItem.tscn")
const BUILD_TOOL_MODEL := preload("res://Items/BuildToolItem.tscn")
const SMOKE_MODEL := preload("res://Items/SmokeItem.tscn")
const IMPULSE_MODEL := preload("res://Items/ImpulseItem.tscn")

var _slots: Array[Panel] = []
var _icons: Array[TextureRect] = []
var _names: Array[Label] = []
var _thrown_tag: Label
## Grenade slot index -> its "xN" label.
var _counts: Dictionary = {}
var _toast: Label
var _toast_tween: Tween
var _bat_icon: Texture2D
var _build_icon: Texture2D
var _smoke_icon: Texture2D
var _impulse_icon: Texture2D
var _selected := -1
var _shown_key := ""


func _init() -> void:
	name = "Hotbar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_bat_icon = IconRenderer.render(self, BAT_MODEL, ICON_SIZE, 90.0, -10.0, 1.0, 45.0)
	_build_icon = IconRenderer.render(self, BUILD_TOOL_MODEL, ICON_SIZE, 90.0, -10.0, 1.0, 45.0)
	_smoke_icon = IconRenderer.render(self, SMOKE_MODEL, ICON_SIZE, 90.0, -10.0, 1.0, 0.0)
	_impulse_icon = IconRenderer.render(self, IMPULSE_MODEL, ICON_SIZE, 90.0, -10.0, 1.0, 0.0)
	for i in SLOT_NAMES.size():
		_add_slot(i)
	_thrown_tag = HudStyle.caps(9, HudStyle.DANGER)
	_thrown_tag.text = "THROWN"
	_thrown_tag.position = Vector2(SLOT_SIZE.x - 54, 4)
	_slots[0].add_child(_thrown_tag)
	for slot_index: int in [SMOKE_SLOT, IMPULSE_SLOT]:
		var count := HudStyle.label(11, HudStyle.TEXT, HudStyle.SEMIBOLD)
		count.position = Vector2(SLOT_SIZE.x - 26, 3)
		_slots[slot_index].add_child(count)
		_counts[slot_index] = count
	_toast = HudStyle.caps(12, HudStyle.TEXT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	add_child(_toast)
	resized.connect(_layout)
	_layout()


## Call once per frame with the held item, whether the bat is still in hand
## and how many smoke and impulse grenades are left.
func update(equipped: String, has_bat: bool, smoke_left: int, impulse_left: int) -> void:
	var selected := maxi(HeldItems.ORDER.find(equipped), 0)
	var key := "%s|%s|%d|%d" % [equipped, has_bat, smoke_left, impulse_left]
	if key == _shown_key:
		return
	var first := _shown_key.is_empty()
	_shown_key = key
	_icons[0].modulate = Color.WHITE if has_bat else FISTS_TINT
	_thrown_tag.visible = not has_bat
	_names[0].text = "BAT" if has_bat else "FISTS"
	_show_count(SMOKE_SLOT, smoke_left)
	_show_count(IMPULSE_SLOT, impulse_left)
	if selected != _selected:
		_selected = selected
		for i in _slots.size():
			_select(i, i == selected)
	if not first:
		_show_toast(_toast_text(selected, has_bat))


func _add_slot(index: int) -> void:
	var slot := Panel.new()
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.size = SLOT_SIZE
	slot.add_theme_stylebox_override("panel", _slot_box(false))
	slot.material = HudStyle.glass_material()
	add_child(slot)
	var icon := TextureRect.new()
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.material = HudStyle.icon_material()
	var rects: Array[Rect2] = [ICON_RECT, BUILD_ICON_RECT, SMOKE_ICON_RECT, SMOKE_ICON_RECT]
	var textures: Array[Texture2D] = [_bat_icon, _build_icon, _smoke_icon, _impulse_icon]
	icon.position = rects[index].position
	icon.size = rects[index].size
	icon.texture = textures[index]
	slot.add_child(icon)
	var number := HudStyle.label(11, HudStyle.TEXT_DIM, HudStyle.SEMIBOLD)
	number.text = str(index + 1)
	number.position = Vector2(7, 3)
	slot.add_child(number)
	var item_name := HudStyle.caps(9)
	item_name.text = SLOT_NAMES[index]
	item_name.position = Vector2(7, SLOT_SIZE.y - 16)
	slot.add_child(item_name)
	_slots.append(slot)
	_icons.append(icon)
	_names.append(item_name)


func _show_count(slot_index: int, left: int) -> void:
	(_counts[slot_index] as Label).text = "x%d" % left
	_icons[slot_index].modulate = Color.WHITE if left > 0 else FISTS_TINT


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
	slot.material = HudStyle.glass_material(on)
	_names[index].add_theme_color_override("font_color", HudStyle.ACCENT if on else HudStyle.TEXT_DIM)
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, "position:y", _slot_y(on), ANIM_TIME)
	tween.tween_property(slot, "modulate:a", 1.0 if on else IDLE_ALPHA, ANIM_TIME)


func _slot_box(on: bool) -> StyleBoxFlat:
	var box := HudStyle.panel_box(HudStyle.ACCENT if on else HudStyle.PANEL_BORDER)
	if on:
		box.border_width_top = TOP_LINE
	return box


func _toast_text(selected: int, has_bat: bool) -> String:
	if selected == 0:
		return "BAT" if has_bat else "FISTS  ·  BAT THROWN"
	return SLOT_NAMES[selected]


func _show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(TOAST_HOLD)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, TOAST_FADE)
