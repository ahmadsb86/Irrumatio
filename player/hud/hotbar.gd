class_name Hotbar
extends Control

## Item slots at the bottom of the screen, one per HeldItems.ORDER, each with its
## key and, for what runs out, how many are left: bat (or fists without one),
## floor, ramp, the three teleport pieces, impulse and smoke grenades. What there
## is none of is dim. Flat slots with grey silhouette icons of the held
## models (rendered once by IconRenderer); the held slot lifts and turns mint,
## and a small label above the bar names it on every change. Owning peer only.

## Square, so eight fit between the health panel and the speedometer in a small window.
const SLOT_SIZE := Vector2(58, 58)
const ICON_SIZE := 128
const ICON_RECT := Rect2(4, 5, 50, 42)
const BUILD_ICON_RECT := Rect2(10, 10, 38, 32)
## The grenades are small and round: drawn smaller still.
const GRENADE_ICON_RECT := Rect2(12, 11, 34, 30)
const TELEPORT_ICON_RECT := Rect2(11, 8, 36, 36)
## HeldItems.ORDER.size(), as a constant for layouts beside the bar.
const SLOT_COUNT := 8
const GAP := 6
## How a floor and a ramp are looked at for their icons: yaw and pitch, degrees.
const FLOOR_VIEW := Vector2(30.0, -28.0)
const RAMP_VIEW := Vector2(15.0, -10.0)  # nearly from the side, where the slope shows
const BOTTOM_MARGIN := 22.0
const LIFT := 5.0
const ANIM_TIME := 0.14
const IDLE_ALPHA := 0.6
## The label sits over the button hints (ToolHintPanel), which are right over the slots.
const TOAST_ABOVE := ToolHintPanel.MAX_HEIGHT + ToolHintPanel.ABOVE_SLOT + LIFT + 24.0
const TOAST_HOLD := 1.1
const TOAST_FADE := 0.35
const FISTS_TINT := Color(1.0, 1.0, 1.0, 0.25)
const TOP_LINE := 2

const BAT_MODEL := preload("res://Items/BatItem.tscn")
const FLOOR_MODEL := preload("res://floor.tscn")
const RAMP_MODEL := preload("res://Ramp.tscn")
const SMOKE_MODEL := preload("res://Items/SmokeItem.tscn")
const IMPULSE_MODEL := preload("res://Items/ImpulseItem.tscn")

var _slots: Array[Panel] = []
var _icons: Array[TextureRect] = []
var _names: Array[Label] = []
## Item -> its "xN" label, for what runs out.
var _counts: Dictionary[String, Label] = {}
var _toast: Label
var _toast_tween: Tween
var _selected := -1
var _shown_key := ""


func _init() -> void:
	name = "Hotbar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	for item in HeldItems.ORDER:
		_add_slot(item)
	_toast = HudStyle.caps(12, HudStyle.TEXT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.modulate.a = 0.0
	add_child(_toast)
	resized.connect(_layout)
	_layout()


## Call once per frame with what the player holds and has left.
func update(items: HeldItems) -> void:
	var counts: Array[int] = []
	var usable: Array[bool] = []
	for item in HeldItems.ORDER:
		counts.append(items.count(item))
		usable.append(counts[-1] != 0 and (item != HeldItems.BAT or items.has_bat))
	var key := "%s|%s|%s" % [items.equipped, usable, counts]
	if key == _shown_key:
		return
	var first := _shown_key.is_empty()
	_shown_key = key
	_names[0].text = "BAT" if items.has_bat else "FISTS"
	for i in _slots.size():
		_icons[i].modulate = Color.WHITE if usable[i] else FISTS_TINT
		if counts[i] >= 0:
			var count := _counts[HeldItems.ORDER[i]]
			count.text = "x%d" % counts[i]
			count.modulate = _icons[i].modulate
	var selected := HeldItems.ORDER.find(items.equipped)
	if selected != _selected:
		_selected = selected
		for i in _slots.size():
			_select(i, i == selected)
	if not first:
		_show_toast(_names[selected].text)


## Where the held slot comes to rest, for what is drawn over it.
func held_rect() -> Rect2:
	return Rect2(_slots[maxi(_selected, 0)].position.x, _slot_y(true), SLOT_SIZE.x, SLOT_SIZE.y)


## The whole row of slots.
func bar_rect() -> Rect2:
	var total := SLOT_SIZE.x * _slots.size() + GAP * (_slots.size() - 1)
	return Rect2((size.x - total) * 0.5, _slot_y(false), total, SLOT_SIZE.y)


func _add_slot(item: String) -> void:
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
	var rect := _icon_rect(item)
	icon.position = rect.position
	icon.size = rect.size
	icon.texture = _icon_of(item)
	slot.add_child(icon)
	var number := HudStyle.label(11, HudStyle.TEXT_DIM, HudStyle.SEMIBOLD)
	number.text = OS.get_keycode_string(HeldItems.KEYS[item])
	number.position = Vector2(5, 3)
	slot.add_child(number)
	var item_name := HudStyle.caps(9)
	item_name.text = item.to_upper()
	item_name.position = Vector2(5, SLOT_SIZE.y - 15)
	slot.add_child(item_name)
	_slots.append(slot)
	_icons.append(icon)
	_names.append(item_name)
	if HeldItems.runs_out(item):
		var count := HudStyle.label(11, HudStyle.TEXT, HudStyle.SEMIBOLD)
		count.position = Vector2(SLOT_SIZE.x - 19, 3)
		slot.add_child(count)
		_counts[item] = count


func _icon_of(item: String) -> Texture2D:
	if HeldItems.is_teleport(item):
		return IconRenderer.render(self, TeleportModel.scene(item), ICON_SIZE, 0.0, -10.0)
	match item:
		HeldItems.FLOOR:
			return IconRenderer.render(self, FLOOR_MODEL, ICON_SIZE, FLOOR_VIEW.x, FLOOR_VIEW.y)
		HeldItems.RAMP:
			return IconRenderer.render(self, RAMP_MODEL, ICON_SIZE, RAMP_VIEW.x, RAMP_VIEW.y)
		HeldItems.SMOKE:
			return IconRenderer.render(self, SMOKE_MODEL, ICON_SIZE, 90.0, -10.0)
		HeldItems.IMPULSE:
			return IconRenderer.render(self, IMPULSE_MODEL, ICON_SIZE, 90.0, -10.0)
	return IconRenderer.render(self, BAT_MODEL, ICON_SIZE, 90.0, -10.0, 1.0, 45.0)


static func _icon_rect(item: String) -> Rect2:
	if HeldItems.is_teleport(item):
		return TELEPORT_ICON_RECT
	if HeldItems.is_build(item):
		return BUILD_ICON_RECT
	return ICON_RECT if item == HeldItems.BAT else GRENADE_ICON_RECT


func _layout() -> void:
	var x := bar_rect().position.x
	for i in _slots.size():
		_slots[i].position = Vector2(x, _slot_y(i == _selected))
		x += SLOT_SIZE.x + GAP
	_toast.size = Vector2(300, 18)
	_toast.position = Vector2((size.x - _toast.size.x) * 0.5, _slot_y(false) - TOAST_ABOVE)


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


func _show_toast(text: String) -> void:
	_toast.text = text
	if _toast_tween:
		_toast_tween.kill()
	_toast.modulate.a = 1.0
	_toast_tween = create_tween()
	_toast_tween.tween_interval(TOAST_HOLD)
	_toast_tween.tween_property(_toast, "modulate:a", 0.0, TOAST_FADE)
