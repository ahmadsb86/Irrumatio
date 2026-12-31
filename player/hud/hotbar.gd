class_name Hotbar
extends Control

## Item slots at the bottom of the screen, one for each thing the player has, in
## HeldItems.ORDER: its key, its icon and, for what runs out, how many are left.
## What it doesn't have isn't shown, bare fists included; a teleport kind whose
## pieces are all placed stays, dim, since holding it picks them up. No names:
## those are in the shop. Flat slots with grey silhouette icons of the held
## models (rendered once by IconRenderer); the held slot lifts and turns mint.
## Owning peer only.

const SLOT_SIZE := Vector2(58, 58)
## The icons are rendered this many times as big as they are shown, then shrunk: smooth edges.
const ICON_DETAIL := 2.0
const ICON_RECT := Rect2(5, 9, 48, 46)
const BUILD_ICON_RECT := Rect2(6, 11, 46, 44)
## The build tool is seen as it is in the hand (degrees), so the two match.
const BUILD_YAW := -149.8
const BUILD_PITCH := -57.8
const BUILD_ROLL := -16.9
const BUILD_ZOOM_OUT := 1.25
## The grenades are small and round: drawn smaller still.
const GRENADE_ICON_RECT := Rect2(12, 16, 34, 34)
const TELEPORT_ICON_RECT := Rect2(9, 13, 40, 40)
## HeldItems.ORDER.size(), as a constant for layouts beside the bar.
const SLOT_COUNT := 7
const GAP := 6
const BOTTOM_MARGIN := 22.0
const LIFT := 5.0
const ANIM_TIME := 0.14
const IDLE_ALPHA := 0.6
const EMPTY_TINT := Color(1.0, 1.0, 1.0, 0.25)

const BAT_MODEL := preload("res://Items/BatItem.tscn")
const BUILD_TOOL_MODEL := preload("res://Items/BuildToolItem.tscn")
const SMOKE_MODEL := preload("res://Items/SmokeItem.tscn")
const IMPULSE_MODEL := preload("res://Items/ImpulseItem.tscn")

var _slots: Array[Panel] = []
var _icons: Array[TextureRect] = []
## What each icon is rendered in.
var _views: Array[SubViewport] = []
## Item -> its "×N" label, for what runs out.
var _counts: Dictionary[String, Label] = {}
## On the build slot: what one piece costs now.
var _price: PriceTag
var _selected := -1
var _shown_item := ""
var _shown_has: Array[bool] = []
var _shown_counts: Array[int] = []
## Each slot's key.
var _numbers: Array[Label] = []
var _shown_keys := -1


func _init() -> void:
	name = "Hotbar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	for item in HeldItems.ORDER:
		_add_slot(item)
	resized.connect(_layout)
	resized.connect(_place_heights)
	get_viewport().size_changed.connect(_size_icons)  # after HudScale's own, which came first
	_layout()
	_place_heights()
	_size_icons()


## Call once per frame with what the player holds and has left.
func update(items: HeldItems) -> void:
	if _shown_keys != Keybinds.version:
		_show_keys()
	var has: Array[bool] = []
	var counts: Array[int] = []
	for item in HeldItems.ORDER:
		has.append(items.has_bat if item == HeldItems.BAT else items.has(item))
		counts.append(items.count(item))
	if items.equipped == _shown_item and has == _shown_has and counts == _shown_counts:
		return
	_shown_item = items.equipped
	_shown_has = has
	_shown_counts = counts
	for i in _slots.size():
		_slots[i].visible = has[i]
		_icons[i].modulate = EMPTY_TINT if counts[i] == 0 else Color.WHITE
		if counts[i] >= 0:
			var count := _counts[HeldItems.ORDER[i]]
			count.text = "×%d" % counts[i]
			count.modulate = _icons[i].modulate
	var selected := HeldItems.ORDER.find(items.equipped)
	if selected != _selected:
		_selected = selected
		for i in _slots.size():
			_select(i, i == selected)
	_layout()


## Call once per frame with what a build costs (0 = free) and whether it can be paid.
func update_price(price: int, payable: bool) -> void:
	_price.update(price, payable)


## Where the held slot comes to rest, for what is drawn over it. Empty for bare
## fists, which have no slot.
func held_rect() -> Rect2:
	var slot := _slots[maxi(_selected, 0)]
	return Rect2(slot.position.x, _slot_y(true), SLOT_SIZE.x, SLOT_SIZE.y) if slot.visible else Rect2()


## The room the bar has when every slot shows; other panels start beside it.
func bar_rect() -> Rect2:
	var total := SLOT_SIZE.x * SLOT_COUNT + GAP * (SLOT_COUNT - 1)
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
	if item != HeldItems.BUILD:  # in its own colours, or it is just a hammer shape
		icon.material = HudStyle.icon_material()
	var rect := _icon_rect(item)
	icon.position = rect.position
	icon.size = rect.size
	icon.texture = _icon_of(item)
	_views.append(get_child(-1) as SubViewport)
	slot.add_child(icon)
	var number := HudStyle.label(11, HudStyle.TEXT_DIM, HudStyle.SEMIBOLD)
	number.position = Vector2(5, 3)
	slot.add_child(number)
	_numbers.append(number)
	_slots.append(slot)
	_icons.append(icon)
	if item == HeldItems.BUILD:
		_price = PriceTag.new()
		_price.position = Vector2(SLOT_SIZE.x - 5, 11)
		slot.add_child(_price)
	if HeldItems.runs_out(item):
		var count := HudStyle.label(11, HudStyle.TEXT, HudStyle.SEMIBOLD)
		count.position = Vector2(SLOT_SIZE.x - 19, 3)
		slot.add_child(count)
		_counts[item] = count


func _show_keys() -> void:
	_shown_keys = Keybinds.version
	for i in _numbers.size():
		var key := HeldItems.KEYS[HeldItems.ORDER[i]]
		_numbers[i].text = Keybinds.short_name(Keybinds.bound(key)).to_upper()


func _size_icons() -> void:
	var zoom := get_global_transform().get_scale().x * ICON_DETAIL
	for i in _views.size():
		var side := maxi(roundi(minf(_icons[i].size.x, _icons[i].size.y) * zoom), 1)
		if _views[i].size.x != side:
			_views[i].size = Vector2i(side, side)
			_views[i].render_target_update_mode = SubViewport.UPDATE_ONCE


func _icon_of(item: String) -> Texture2D:
	if HeldItems.is_teleport(item):
		return IconRenderer.render(self, TeleportModel.scene(item), roundi(SLOT_SIZE.x), 0.0, -10.0)
	match item:
		HeldItems.BUILD:
			return IconRenderer.render(
				self, BUILD_TOOL_MODEL, roundi(SLOT_SIZE.x), BUILD_YAW, BUILD_PITCH, 1.0, BUILD_ROLL, BUILD_ZOOM_OUT
			)
		HeldItems.SMOKE:
			return IconRenderer.render(self, SMOKE_MODEL, roundi(SLOT_SIZE.x), 90.0, -10.0)
		HeldItems.IMPULSE:
			return IconRenderer.render(self, IMPULSE_MODEL, roundi(SLOT_SIZE.x), 90.0, -10.0)
	return IconRenderer.render(self, BAT_MODEL, roundi(SLOT_SIZE.x), 90.0, -10.0, 1.0, 45.0)


static func _icon_rect(item: String) -> Rect2:
	if HeldItems.is_teleport(item):
		return TELEPORT_ICON_RECT
	if item == HeldItems.BUILD:
		return BUILD_ICON_RECT
	return ICON_RECT if item == HeldItems.BAT else GRENADE_ICON_RECT


# The shown slots side by side in the middle. Their height is _select's to animate.
func _layout() -> void:
	var shown := _slots.filter(func(slot: Panel) -> bool: return slot.visible)
	var x := (size.x - SLOT_SIZE.x * shown.size() - GAP * (shown.size() - 1)) * 0.5
	for slot: Panel in shown:
		slot.position.x = x
		x += SLOT_SIZE.x + GAP


func _place_heights() -> void:
	for i in _slots.size():
		_slots[i].position.y = _slot_y(i == _selected)


func _slot_y(selected: bool) -> float:
	return size.y - BOTTOM_MARGIN - SLOT_SIZE.y - (LIFT if selected else 0.0)


func _select(index: int, on: bool) -> void:
	var slot := _slots[index]
	slot.add_theme_stylebox_override("panel", _slot_box(on))
	slot.material = HudStyle.glass_material(on)
	var height := _slot_y(on)
	var alpha := 1.0 if on else IDLE_ALPHA
	if not slot.visible:  # nobody sees it move, and each moving slot costs time
		slot.position.y = height
		slot.modulate.a = alpha
		return
	if is_equal_approx(slot.position.y, height) and is_equal_approx(slot.modulate.a, alpha):
		return
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(slot, "position:y", height, ANIM_TIME)
	tween.tween_property(slot, "modulate:a", alpha, ANIM_TIME)


func _slot_box(on: bool) -> StyleBoxFlat:
	return HudStyle.panel_box(HudStyle.ACCENT if on else HudStyle.PANEL_BORDER)
