class_name ToolHintPanel
extends Control

## The held tool's buttons, right over its hotbar slot: for each a tiny diagram
## of what it does, the button and a word (ToolHints). With a teleport out there
## is one short line above them. Slides along as the tool changes. Owning peer
## only; it only reads.

const PAD := Vector2(12, 8)
const CELL_GAP := 14.0
const MIN_CELL := HintDiagram.SIZE.x
## Between a diagram and the row under it, and between a button and its word.
const ROW_GAP := 6.0
const WORD_GAP := 6.0
const WORD_SIZE := 10
const LINE_SIZE := 11
const LINE_HEIGHT := 20.0
const HOLD_WORD := "HOLD"
## Between the panel and the held slot.
const ABOVE_SLOT := 9.0
const POINTER := 5.0
## Without the line of text, and with it.
const BASE_HEIGHT := PAD.y * 2.0 + HintDiagram.SIZE.y + ROW_GAP + KeyGlyph.HEIGHT
const MAX_HEIGHT := BASE_HEIGHT + LINE_HEIGHT
const SLIDE_TIME := 0.14
const SPENT_ALPHA := 0.35
## Darkens the glass, so mint lines read over a mint floor too.
const SHADE := Color(0.02, 0.04, 0.05, 0.5)

## The glass draws apart from what lies on it: its material eats black, and so
## would the text's shadows.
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


## Call once per frame. `slot` is the held slot on screen, `bar` the whole hotbar.
func update(items: HeldItems, slot: Rect2, bar: Rect2) -> void:
	var state: Array = [items.equipped, items.has_bat, items.can_throw(), slot, bar]
	state.append_array([items.teleport_kind, items.teleports_left() > 0])
	if state == _shown:
		return
	var same_bar: bool = not _shown.is_empty() and _shown[4] == bar
	_shown = state
	_hints = ToolHints.for_items(items)
	_line = ToolHints.line_for(items)
	_width = _content_width() + PAD.x * 2.0
	# Over the slot, but not past the bar's ends, where the other panels are.
	var left := clampf(slot.get_center().x - _width * 0.5, bar.position.x, maxf(bar.position.x, bar.end.x - _width))
	if _slide:
		_slide.kill()
	if same_bar:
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
	var cells := CELL_GAP * (_hints.size() - 1)
	for hint in _hints:
		cells += _cell_width(hint)
	return maxf(cells, _text_width(_line, LINE_SIZE, HudStyle.REGULAR, 0))


func _cell_width(hint: ToolHints.Hint) -> float:
	return maxf(MIN_CELL, _row_width(hint))


func _row_width(hint: ToolHints.Hint) -> float:
	var hold := _caps_width(HOLD_WORD) + WORD_GAP if hint.hold else 0.0
	return KeyGlyph.width(hint.press) + WORD_GAP + hold + _caps_width(hint.word)


func _caps_width(text: String) -> float:
	return _text_width(text, WORD_SIZE, HudStyle.SEMIBOLD, HudStyle.CAPS_SPACING)


func _text_width(text: String, font_size: int, weight: int, spacing: int) -> float:
	return HudStyle.font(weight, spacing).get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x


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
		var line_base := _baseline(y, LINE_HEIGHT - ROW_GAP, LINE_SIZE, HudStyle.REGULAR)
		HudStyle.draw_text(_content, _line, middle, line_base, LINE_SIZE, HudStyle.TEXT, HudStyle.REGULAR)
		y += LINE_HEIGHT
	var cells := CELL_GAP * (_hints.size() - 1)
	for hint in _hints:
		cells += _cell_width(hint)
	var x := middle - cells * 0.5
	for hint in _hints:
		var cell := _cell_width(hint)
		_draw_hint(hint, x + cell * 0.5, y)
		x += cell + CELL_GAP


func _draw_hint(hint: ToolHints.Hint, middle: float, top: float) -> void:
	HintDiagram.draw(_content, hint.diagram, Vector2(roundf(middle - HintDiagram.SIZE.x * 0.5), top))
	var row := top + HintDiagram.SIZE.y + ROW_GAP
	var x := roundf(middle - _row_width(hint) * 0.5)
	KeyGlyph.draw(_content, hint.press, Vector2(x, row))
	x += KeyGlyph.width(hint.press) + WORD_GAP
	var base := _baseline(row, KeyGlyph.HEIGHT, WORD_SIZE, HudStyle.SEMIBOLD)
	if hint.hold:
		x = _draw_word(HOLD_WORD, x, base, HudStyle.TEXT_DIM) + WORD_GAP
	_draw_word(hint.word, x, base, HudStyle.TEXT if hint.ready else Color(HudStyle.TEXT, SPENT_ALPHA))


## Draws a word from `x` on and returns where it ends.
func _draw_word(text: String, x: float, base: float, color: Color) -> float:
	var wide := _caps_width(text)
	var spacing := HudStyle.CAPS_SPACING
	HudStyle.draw_text(_content, text, x + wide * 0.5, base, WORD_SIZE, color, HudStyle.SEMIBOLD, spacing)
	return x + wide


## The baseline that centres capitals in a row, whatever the font.
func _baseline(top: float, height: float, font_size: int, weight: int) -> float:
	var font := HudStyle.font(weight)
	return roundf(top + (height + font.get_ascent(font_size) - font.get_descent(font_size)) * 0.5)
