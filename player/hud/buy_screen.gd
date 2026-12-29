class_name BuyScreen
extends Control

## The buy menu: a frosted board with a row of cards per category (bat,
## grenades, teleports, movement), the credits balance, and the respawn countdown
## with a draining line while there is one. Left click buys, right click gives
## a queued item back. Owning peer only: it shows what update() is given and
## emits signals; it sends no RPCs, reads no player and leaves the mouse mode alone.

signal buy_pressed(item: String)
signal refund_pressed(item: String)

const SOON := "COMING SOON"
const COLUMNS := 4
## Layout in design units; _unit turns them into pixels (the HUD isn't stretched
## with the window, so text is drawn at its real size and stays sharp).
const BOARD := Vector2(920, 646)
const MARGIN := 24.0
## Top edge of the first row, and the bottom of the header strip above it.
const HEADER := 72.0
const HEADER_LINE := 60.0
const GUTTER := 118.0
const GAP := 10.0
const ROW_GAP := 12.0
const ROW_HEIGHTS: Array[float] = [126.0, 126.0, 126.0, 126.0]
const ROW_LABELS: Array[String] = ["BAT", "GRENADES", "TELEPORTS", "MOVEMENT"]
const LABEL_SIZE := 12.0

## Share of the window the board may take: about half its area.
const MAX_SHARE := Vector2(0.71, 0.71)

## Icon squares as shares of the card's height; the bat is drawn corner to
## corner in its square, so turning it 45 degrees lays it flat.
const BAT_ICON_SHARE := 1.7
const GRENADE_ICON_SHARE := 0.66
const TELEPORT_ICON_SHARE := 0.72
const SLIDE_ICON_SHARE := 0.5
## Three chevrons over a line: a dash along the ground.
const SLIDE_ICON := """<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" fill="none" stroke="#fff"
stroke-width="2"><path d="M3 5l6 6-6 6" opacity=".35"/><path d="M9 5l6 6-6 6" opacity=".65"/>
<path d="M15 5l6 6-6 6"/><path d="M3 21h18"/></svg>"""
const BAT_ICON_TURN := -45.0
const TELEPORT_ICON_YAW := 0.0
## Drawn a little smaller in its square, or the corners cut off its ends.
const BAT_ICON_ZOOM_OUT := 1.13

const BLUR_LOD := 4.5
const DARKEN := 0.68
const TINT_SHARE := 0.07
const SCRIM := Color(0.0, 0.0, 0.0, 0.35)
const OPEN_TIME := 0.18
const CLOSE_TIME := 0.11
const SLIDE := 16.0

var _open := false
var _unit := 1.0
var _credits := 0
var _owns_bat := false
var _pending: Dictionary = {}
## Teleport kind or the slide -> how many the player has already.
var _kept: Dictionary = {}
var _home := Vector2.ZERO

var _board: Panel
var _header: BuyHeader
## Draws the row names.
var _labels: Control
var _rows: Array[Array] = []
var _items: Array[BuyCard] = []
## Holds the icon viewports, so a new window size can replace them all.
var _icon_studio: Node
var _icon_unit := 0.0
var _fade_tween: Tween


func _init() -> void:
	name = "BuyScreen"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	mouse_force_pass_scroll_events = false  # the wheel must not switch items behind it
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	modulate.a = 0.0


func _ready() -> void:
	var scrim := ColorRect.new()
	scrim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	scrim.color = SCRIM
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	add_child(scrim)
	# Glass drawn earlier (the hotbar) already took the screen copy glass
	# reads; take a new one so what lies under the board is in it.
	var copy := BackBufferCopy.new()
	copy.copy_mode = BackBufferCopy.COPY_MODE_VIEWPORT
	add_child(copy)
	_board = Panel.new()
	_board.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_board.material = _board_material()
	_board.add_theme_stylebox_override("panel", HudStyle.panel_box())
	add_child(_board)
	_header = BuyHeader.new()
	_board.add_child(_header)
	_labels = Control.new()
	_labels.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_labels.draw.connect(_draw_labels)
	_board.add_child(_labels)
	_add_cards()
	_refresh_cards()
	resized.connect(_layout)
	_layout()


func open() -> void:
	if _open:
		return
	_open = true
	visible = true
	mouse_filter = Control.MOUSE_FILTER_STOP
	if _icon_unit != _unit:
		_render_icons()
	_fade(1.0, OPEN_TIME)
	# It can open in the middle of a swing: only a click made after seeing it buys.
	_fade_tween.tween_callback(_set_cards_live.bind(true))


func close() -> void:
	if not _open:
		return
	_open = false
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_set_cards_live(false)
	_fade(0.0, CLOSE_TIME)
	_fade_tween.tween_callback(hide)


func is_open() -> bool:
	return _open


## Call every frame, open or not. `pending` is item id -> how many are bought
## but not spawned with yet; `respawn_left` (seconds) is 0 when not waiting.
## `kept` is teleport kind (placed or not) or the slide -> how many the player has.
func update(credits: int, owns_bat: bool, pending: Dictionary, respawn_left: float, kept: Dictionary = {}) -> void:
	_header.set_respawn_left(maxf(respawn_left, 0.0))
	if credits == _credits and owns_bat == _owns_bat and pending == _pending and kept == _kept:
		return
	if credits != _credits:
		_header.set_credits(credits, _open)
	_credits = credits
	_owns_bat = owns_bat
	_pending = pending.duplicate()  # the caller may go on changing its own
	_kept = kept.duplicate()
	_refresh_cards()


func _set_cards_live(on: bool) -> void:
	for card in _items:
		card.set_live(on)


func _add_cards() -> void:
	var bat_price := ShopRules.price(HeldItems.BAT)
	var bat := BuyCard.for_item(HeldItems.BAT, "BAT", bat_price, BAT_ICON_SHARE, BAT_ICON_TURN)
	var impulse_price := ShopRules.price(HeldItems.IMPULSE)
	var impulse := BuyCard.for_item(HeldItems.IMPULSE, "IMPULSE", impulse_price, GRENADE_ICON_SHARE)
	var smoke_price := ShopRules.price(HeldItems.SMOKE)
	var smoke := BuyCard.for_item(HeldItems.SMOKE, "SMOKE", smoke_price, GRENADE_ICON_SHARE)
	var slide := BuyCard.for_item(ShopRules.SLIDE, "SLIDE", ShopRules.price(ShopRules.SLIDE), SLIDE_ICON_SHARE)
	var teleports: Array[BuyCard] = []
	for kind in TeleportPiece.KINDS:
		teleports.append(BuyCard.for_item(kind, kind.to_upper(), ShopRules.price(kind), TELEPORT_ICON_SHARE))
	_rows = [
		[bat, BuyCard.coming_soon(SOON), BuyCard.coming_soon(SOON)],
		[impulse, smoke, BuyCard.coming_soon(SOON), BuyCard.coming_soon(SOON)],
		teleports + [BuyCard.coming_soon(SOON)] as Array[BuyCard],
		[slide, BuyCard.coming_soon(SOON), BuyCard.coming_soon(SOON), BuyCard.coming_soon(SOON)],
	]
	_items = [bat, impulse, smoke]
	_items.append_array(teleports)
	_items.append(slide)
	for row: Array in _rows:
		for card: BuyCard in row:
			_board.add_child(card)
	for card in _items:
		card.pressed.connect(buy_pressed.emit)
		card.refund_pressed.connect(refund_pressed.emit)


func _refresh_cards() -> void:
	for card in _items:
		var state := BuyCard.State.TOO_EXPENSIVE
		var slide_owned := card.item == ShopRules.SLIDE and ShopRules.pending_count(_kept, card.item) > 0
		if slide_owned or (card.item == HeldItems.BAT and _owns_bat):
			state = BuyCard.State.OWNED
		elif ShopRules.can_buy(_credits, _owns_bat, _pending, card.item, _kept):
			state = BuyCard.State.AVAILABLE
		elif ShopRules.is_maxed(_owns_bat, _pending, card.item, _kept):
			state = BuyCard.State.MAXED
		card.show_state(state, ShopRules.pending_count(_pending, card.item))


func _layout() -> void:
	var room := size * MAX_SHARE
	_unit = maxf(minf(room.x / BOARD.x, room.y / BOARD.y), 0.1)
	_board.size = (BOARD * _unit).round()
	_home = ((size - _board.size) * 0.5).round()
	_board.position = _home
	var y := HEADER
	for i in _rows.size():
		_layout_row(_rows[i], y, ROW_HEIGHTS[i])
		y += ROW_HEIGHTS[i] + ROW_GAP
	var strip := Rect2(MARGIN, MARGIN * 0.5, BOARD.x - MARGIN * 2.0, HEADER_LINE - MARGIN * 0.5)
	_header.place(Rect2((strip.position * _unit).round(), (strip.size * _unit).round()), _unit)
	_labels.queue_redraw()
	if _open:
		_render_icons()


# Cards share the four columns; a row with fewer gives the spare ones to its first card.
func _layout_row(row: Array, y: float, height: float) -> void:
	var left := MARGIN + GUTTER
	var step := (BOARD.x - MARGIN - left + GAP) / COLUMNS
	var column := 0
	for i in row.size():
		var span := COLUMNS - row.size() + 1 if i == 0 else 1
		var from := (Vector2(left + column * step, y) * _unit).round()
		var to := (Vector2(left + (column + span) * step - GAP, y + height) * _unit).round()
		var card: BuyCard = row[i]
		card.place(Rect2(from, to - from), _unit)
		column += span


# The icons are drawn at the size they are shown at, so they stay crisp.
func _render_icons() -> void:
	if _icon_studio:
		_icon_studio.queue_free()
	_icon_studio = Node.new()
	add_child(_icon_studio)
	_icon_unit = _unit
	var models: Array[PackedScene] = [HeldItems.BAT_SCENE, HeldItems.IMPULSE_SCENE, HeldItems.SMOKE_SCENE]
	for kind in TeleportPiece.KINDS:
		models.append(TeleportModel.scene(kind))
	for i in _items.size():
		var card := _items[i]
		if card.item == ShopRules.SLIDE:
			card.set_svg_icon(SLIDE_ICON)
			continue
		var side := maxi(roundi(card.icon_side()), 1)
		var roll := 45.0 if card.item == HeldItems.BAT else 0.0
		var yaw := TELEPORT_ICON_YAW if card.item in TeleportPiece.KINDS else 90.0
		card.set_icon(IconRenderer.render(_icon_studio, models[i], side, yaw, -10.0, 1.0, roll))
		if card.item == HeldItems.BAT:
			(_icon_studio.get_child(-1) as SubViewport).get_camera_3d().size *= BAT_ICON_ZOOM_OUT


func _draw_labels() -> void:
	var font := HudStyle.font(HudStyle.SEMIBOLD, HudStyle.CAPS_SPACING)
	var font_size := roundi(LABEL_SIZE * _unit)
	var y := HEADER
	for i in ROW_LABELS.size():
		var baseline := (y + ROW_HEIGHTS[i] * 0.5) * _unit + font_size * BuyCard.HALF_CAPITAL
		var at := Vector2(MARGIN * _unit, baseline).round()
		_labels.draw_string(font, at, ROW_LABELS[i], HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, HudStyle.TEXT)
		y += ROW_HEIGHTS[i] + ROW_GAP


# HudStyle's glass, blurred and darkened more: there is a lot to read on it.
func _board_material() -> ShaderMaterial:
	var mat := HudStyle.glass_material().duplicate() as ShaderMaterial
	mat.set_shader_parameter("blur_lod", BLUR_LOD)
	mat.set_shader_parameter("darken", DARKEN)
	mat.set_shader_parameter("tint_share", TINT_SHARE)
	return mat


func _fade(to: float, time: float) -> void:
	if _fade_tween:
		_fade_tween.kill()
	if to > 0.0 and modulate.a == 0.0:
		_board.position = _home + Vector2(0.0, SLIDE)
	var goal := _home if to > 0.0 else _home + Vector2(0.0, SLIDE)
	_fade_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_fade_tween.tween_property(self, "modulate:a", to, time)
	_fade_tween.parallel().tween_property(_board, "position", goal, time)
