class_name Hotbar
extends Control

## Item slots at the bottom of the screen, each with its key: bat (or fists
## without one), build tool, smoke grenades, impulse grenades (with how many
## are left) and teleport pieces (one slot: the kind in hand and its count).
## Flat slots with grey silhouette icons of the held
## models (rendered once by IconRenderer); the held slot lifts and turns mint,
## and a small label above the bar names it on every change. Owning peer only.

const SLOT_SIZE := Vector2(96, 58)
const ICON_SIZE := 128
const ICON_RECT := Rect2(18, 3, 62, 46)
## The build tool is drawn smaller than the bat, so it doesn't read as long.
const BUILD_ICON_RECT := Rect2(25, 8, 48, 36)
## The grenade is small and round: drawn smaller still.
const SMOKE_ICON_RECT := Rect2(30, 10, 38, 32)
const TELEPORT_ICON_RECT := Rect2(31, 9, 36, 34)
const SLOT_NAMES: Array[String] = ["BAT", "BUILD", "SMOKE", "IMPULSE", "CROSS"]
## SLOT_NAMES.size(), as a constant for layouts beside the bar.
const SLOT_COUNT := 5
## Slots that show a count of what is left.
const SMOKE_SLOT := 2
const IMPULSE_SLOT := 3
const TELEPORT_SLOT := 4
const GAP := 6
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
const BUILD_TOOL_MODEL := preload("res://Items/BuildToolItem.tscn")
const SMOKE_MODEL := preload("res://Items/SmokeItem.tscn")
const IMPULSE_MODEL := preload("res://Items/ImpulseItem.tscn")

var _slots: Array[Panel] = []
var _icons: Array[TextureRect] = []
var _names: Array[Label] = []
## Grenade slot index -> its "xN" label.
var _counts: Dictionary = {}
var _toast: Label
var _toast_tween: Tween
var _bat_icon: Texture2D
var _build_icon: Texture2D
var _smoke_icon: Texture2D
var _impulse_icon: Texture2D
## Teleport kind -> its icon.
var _teleport_icons: Dictionary[String, Texture2D] = {}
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
	for kind in TeleportPiece.KINDS:
		_teleport_icons[kind] = IconRenderer.render(self, TeleportModel.scene(kind), ICON_SIZE, 0.0, -10.0)
	for i in SLOT_NAMES.size():
		_add_slot(i)
	for slot_index: int in [SMOKE_SLOT, IMPULSE_SLOT, TELEPORT_SLOT]:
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


## Call once per frame with what the player holds and has left.
func update(items: HeldItems) -> void:
	var has_bat := items.has_bat
	var kind := items.teleport_kind
	var selected := maxi(HeldItems.ORDER.find(items.equipped), 0)
	var counts: Array[int] = [items.smoke_left, items.impulse_left, items.teleports_left()]
	var key := "%s|%s|%s|%s" % [items.equipped, has_bat, counts, kind]
	if key == _shown_key:
		return
	var first := _shown_key.is_empty()
	_shown_key = key
	_icons[0].modulate = Color.WHITE if has_bat else FISTS_TINT
	_names[0].text = "BAT" if has_bat else "FISTS"
	_names[TELEPORT_SLOT].text = kind.to_upper()
	_icons[TELEPORT_SLOT].texture = _teleport_icons[kind]
	for i in counts.size():
		_show_count(SMOKE_SLOT + i, counts[i])
	if selected != _selected:
		_selected = selected
		for i in _slots.size():
			_select(i, i == selected)
	if not first:
		_show_toast(_names[selected].text)


## Where the held slot comes to rest, for what is drawn over it.
func held_rect() -> Rect2:
	var bar := bar_rect()
	var x := bar.position.x + (SLOT_SIZE.x + GAP) * maxi(_selected, 0)
	return Rect2(Vector2(x, _slot_y(true)), SLOT_SIZE)


## The whole row of slots.
func bar_rect() -> Rect2:
	var total := SLOT_SIZE.x * _slots.size() + GAP * (_slots.size() - 1)
	return Rect2((size.x - total) * 0.5, _slot_y(false), total, SLOT_SIZE.y)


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
	var rects: Array[Rect2] = [ICON_RECT, BUILD_ICON_RECT, SMOKE_ICON_RECT, SMOKE_ICON_RECT, TELEPORT_ICON_RECT]
	var textures: Array[Texture2D] = [
		_bat_icon, _build_icon, _smoke_icon, _impulse_icon, _teleport_icons[TeleportPiece.CROSS]
	]
	icon.position = rects[index].position
	icon.size = rects[index].size
	icon.texture = textures[index]
	slot.add_child(icon)
	var number := HudStyle.label(11, HudStyle.TEXT_DIM, HudStyle.SEMIBOLD)
	number.text = OS.get_keycode_string(HeldItems.KEYS[HeldItems.ORDER[index]])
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
	var count := _counts[slot_index] as Label
	count.text = "x%d" % left
	count.modulate = Color.WHITE if left > 0 else FISTS_TINT
	_icons[slot_index].modulate = Color.WHITE if left > 0 else FISTS_TINT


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
