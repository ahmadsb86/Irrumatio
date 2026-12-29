class_name ToolHintPanel
extends Control

## The held tool's buttons, right over its hotbar slot: each button drawn beside a tiny
## diagram of what it does (ToolHints), without words. With a teleport out there
## is one short line above them. Slides along as the tool changes. Owning peer
## only; it only reads.

const PAD := Vector2(9, 5)
const CELL_GAP := 12.0
## The diagrams are drawn this much smaller than they are made.
const DIAGRAM_SCALE := 0.7
const DIAGRAM_SIZE := HintDiagram.SIZE * DIAGRAM_SCALE
## Between a button and its diagram.
const KEY_GAP := 5.0
## A button to hold has a line under it, partly mint like the charge bar.
const HOLD_LINE := Vector2(14, 2)
const HOLD_GAP := 2.0
const HOLD_SHARE := 0.6
const LINE_SIZE := 11
const LINE_HEIGHT := 17.0
## Between the panel and the held slot.
const ABOVE_SLOT := 9.0
const POINTER := 5.0
## Without the line of text, and with it.
const BASE_HEIGHT := PAD.y * 2.0 + DIAGRAM_SIZE.y
const MAX_HEIGHT := BASE_HEIGHT + LINE_HEIGHT
const SLIDE_TIME := 0.14
const HOLD_TRACK := Color(1.0, 1.0, 1.0, 0.25)
## Laid over a hint that can't be used now.
const SPENT := Color(0.02, 0.04, 0.05, 0.6)
## Darkens the glass, so mint lines read over a mint floor too.
const SHADE := Color(0.02, 0.04, 0.05, 0.5)

## The glass draws apart from what lies on it: its material eats black, and so
## would it the text's shadow.
var _glass := Control.new()
var _content := Control.new()
var _hints: Array[ToolHints.Hint] = []
var _line := ""
var _shown: Array = []
var _slide: Tween
## The panel's left edge and width, and the middle of the held slot.
var _left := 0.0
var _width := 0.0
var _slot_x := 0.0


func _init() -> void:
	name = "ToolHintPanel"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	for part: Control in [_glass, _content]:
		part.mouse_filter = Control.MOUSE_FILTER_IGNORE
		part.set_anchors_preset(Control.PRESET_FULL_RECT)
		add_child(part)
	_glass.draw.connect(_draw_glass)
	_content.draw.connect(_draw_content)


func _ready() -> void:
	_glass.material = HudStyle.glass_material()


## Call once per frame. `slot` is the held slot on screen (empty: nothing to
## show them over), `bar` the hotbar's room.
func update(items: HeldItems, slot: Rect2, bar: Rect2) -> void:
	var state: Array = [items.equipped, items.has_bat, items.count(items.equipped) != 0, slot, bar]
	if state == _shown:
		return
	var slides: bool = not _shown.is_empty() and _shown[4] == bar and (_shown[3] as Rect2).has_area()
	_shown = state
	visible = slot.has_area()
	if not visible:
		return
	_hints = ToolHints.for_items(items)
	_line = ToolHints.line_for(items)
	_width = _content_width() + PAD.x * 2.0
	# Over the slot, but not past the bar's ends, where the other panels are.
	var left := clampf(slot.get_center().x - _width * 0.5, bar.position.x, maxf(bar.position.x, bar.end.x - _width))
	if _slide:
		_slide.kill()
	if slides:
		_slide = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_slide.tween_method(_move.bind(slot.get_center().x), _left, left, SLIDE_TIME)
	else:
		_move(left, slot.get_center().x)


func _move(left: float, slot_x: float) -> void:
	_left = roundf(left)
	_slot_x = slot_x
	_glass.queue_redraw()
	_content.queue_redraw()


func _box() -> Rect2:
	var height := BASE_HEIGHT if _line.is_empty() else MAX_HEIGHT
	var slot := _shown[3] as Rect2
	return Rect2(_left, slot.position.y - ABOVE_SLOT - height, _width, height)


func _content_width() -> float:
	var font := HudStyle.font()
	return maxf(_cells_width(), font.get_string_size(_line, HORIZONTAL_ALIGNMENT_LEFT, -1, LINE_SIZE).x)


func _cells_width() -> float:
	var out := CELL_GAP * (_hints.size() - 1)
	for hint in _hints:
		out += _cell_width(hint)
	return out


func _cell_width(hint: ToolHints.Hint) -> float:
	return KeyGlyph.width(hint.press) + KEY_GAP + DIAGRAM_SIZE.x


func _draw_glass() -> void:
	if _hints.is_empty():
		return
	var box := _box()
	HudStyle.panel_box().draw(_glass.get_canvas_item(), box)
	var tip := Vector2(_slot_x, box.end.y + POINTER)
	var points: PackedVector2Array = [tip + Vector2(-POINTER, -POINTER), tip + Vector2(POINTER, -POINTER), tip]
	_glass.draw_colored_polygon(points, HudStyle.ACCENT)


func _draw_content() -> void:
	if _hints.is_empty():
		return
	var box := _box()
	_content.draw_rect(box.grow(-1.0), SHADE)
	var middle := box.get_center().x
	var y := box.position.y + PAD.y
	if not _line.is_empty():
		var base := _baseline(y, LINE_HEIGHT - PAD.y)
		HudStyle.draw_text(_content, _line, middle, base, LINE_SIZE, HudStyle.TEXT, HudStyle.REGULAR)
		y += LINE_HEIGHT
	var x := roundf(middle - _cells_width() * 0.5)
	for hint in _hints:
		_draw_hint(hint, Vector2(x, y))
		x += _cell_width(hint) + CELL_GAP


func _draw_hint(hint: ToolHints.Hint, at: Vector2) -> void:
	var key_height := KeyGlyph.HEIGHT + (HOLD_GAP + HOLD_LINE.y if hint.hold else 0.0)
	var key_at := at + Vector2(0, roundf((DIAGRAM_SIZE.y - key_height) * 0.5))
	var key_width := KeyGlyph.width(hint.press)
	KeyGlyph.draw(_content, hint.press, key_at)
	if hint.hold:
		var line := Rect2(key_at + Vector2((key_width - HOLD_LINE.x) * 0.5, KeyGlyph.HEIGHT + HOLD_GAP), HOLD_LINE)
		_content.draw_rect(line, HOLD_TRACK)
		_content.draw_rect(Rect2(line.position, line.size * Vector2(HOLD_SHARE, 1.0)), HudStyle.ACCENT)
	_content.draw_set_transform(at + Vector2(key_width + KEY_GAP, 0), 0.0, Vector2.ONE * DIAGRAM_SCALE)
	HintDiagram.draw(_content, hint.diagram, Vector2.ZERO)
	_content.draw_set_transform(Vector2.ZERO)
	if not hint.ready:
		_content.draw_rect(Rect2(at, Vector2(_cell_width(hint), DIAGRAM_SIZE.y)), SPENT)


## The baseline that centres the line in a row, whatever the font.
func _baseline(top: float, height: float) -> float:
	var font := HudStyle.font()
	return roundf(top + (height + font.get_ascent(LINE_SIZE) - font.get_descent(LINE_SIZE)) * 0.5)
