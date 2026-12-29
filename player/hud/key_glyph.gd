class_name KeyGlyph
extends RefCounted

## Draws the button a hint asks for: a tiny mouse with that button lit, or a
## key cap with its letter. Owning peer only.

const HEIGHT := 18.0

const LINE := 1.0
const MOUSE_WIDTH := 13.0
const MOUSE_RADIUS := 5
## The line under the left and right buttons, from the top of the mouse.
const SPLIT_Y := 7.0
const WHEEL := Rect2(5.0, 3.0, 3.0, 6.0)
## The side buttons stick out this far, so the body moves right by as much.
const SIDE_WIDTH := 3.0
const SIDE_HEIGHT := 4.0
const SIDE_FRONT_Y := 4.0
const SIDE_BACK_Y := 9.0
## The scroll arrow stands beside the mouse: inside it, it is unreadable at 1x.
const ARROW_GAP := 3.0
const ARROW_ROWS := 3
const ARROW_WIDTH := 5.0
const ARROW_Y := 4.0

const KEY_MIN_WIDTH := 18.0
const KEY_PADDING := 5.0
const KEY_FONT_SIZE := 11
## Puts the capitals (8 px tall at this size) in the middle of the cap.
const KEY_BASELINE := 13.0


## How wide draw() will be for this event.
static func width(press: InputEvent) -> float:
	var key := press as InputEventKey
	if key != null:
		var font := HudStyle.font(HudStyle.SEMIBOLD)
		var text_width := font.get_string_size(_key_name(key), HORIZONTAL_ALIGNMENT_LEFT, -1, KEY_FONT_SIZE).x
		return maxf(KEY_MIN_WIDTH, ceilf(text_width) + KEY_PADDING * 2.0)
	var mouse := press as InputEventMouseButton
	if mouse != null:
		if _is_side(mouse.button_index):
			return SIDE_WIDTH + MOUSE_WIDTH
		if _is_scroll(mouse.button_index):
			return MOUSE_WIDTH + ARROW_GAP + ARROW_WIDTH
	return MOUSE_WIDTH


## Draws it with its top left corner at `at`. Call from the canvas item's _draw.
static func draw(canvas: CanvasItem, press: InputEvent, at: Vector2) -> void:
	# Whole pixels, or the 1 px lines smear over two.
	var corner := at.round()
	var key := press as InputEventKey
	if key != null:
		_draw_key(canvas, key, corner)
		return
	var mouse := press as InputEventMouseButton
	if mouse != null:
		_draw_mouse(canvas, mouse.button_index, corner)


static func _draw_key(canvas: CanvasItem, key: InputEventKey, at: Vector2) -> void:
	var size := Vector2(width(key), HEIGHT)
	# An outline is centred on its rect, so half a line inwards keeps it inside.
	canvas.draw_rect(Rect2(at, size).grow(-LINE * 0.5), HudStyle.TEXT, false, LINE)
	HudStyle.draw_text(
		canvas,
		_key_name(key),
		at.x + size.x * 0.5,
		at.y + KEY_BASELINE,
		KEY_FONT_SIZE,
		HudStyle.TEXT,
		HudStyle.SEMIBOLD
	)


static func _draw_mouse(canvas: CanvasItem, button: MouseButton, at: Vector2) -> void:
	var body := at
	if _is_side(button):
		body.x += SIDE_WIDTH
		_draw_side(canvas, at + Vector2(0.0, SIDE_FRONT_Y), button == MOUSE_BUTTON_XBUTTON2)
		_draw_side(canvas, at + Vector2(0.0, SIDE_BACK_Y), button == MOUSE_BUTTON_XBUTTON1)

	var middle := floorf(MOUSE_WIDTH * 0.5)
	if button == MOUSE_BUTTON_LEFT or button == MOUSE_BUTTON_RIGHT:
		var lit := StyleBoxFlat.new()
		lit.bg_color = HudStyle.ACCENT
		var lit_x := LINE
		if button == MOUSE_BUTTON_LEFT:
			lit.corner_radius_top_left = MOUSE_RADIUS - 1
		else:
			lit.corner_radius_top_right = MOUSE_RADIUS - 1
			lit_x = middle + LINE
		canvas.draw_style_box(lit, Rect2(body + Vector2(lit_x, LINE), Vector2(middle - LINE, SPLIT_Y - LINE)))

	var outline := StyleBoxFlat.new()
	outline.draw_center = false
	outline.border_color = HudStyle.TEXT
	outline.set_border_width_all(int(LINE))
	outline.set_corner_radius_all(MOUSE_RADIUS)
	canvas.draw_style_box(outline, Rect2(body, Vector2(MOUSE_WIDTH, HEIGHT)))

	if button == MOUSE_BUTTON_MIDDLE or _is_scroll(button):
		# No button lines here: the lit wheel needs the room to stand out.
		canvas.draw_rect(Rect2(body + WHEEL.position, WHEEL.size), HudStyle.ACCENT)
	else:
		canvas.draw_rect(Rect2(body + Vector2(middle, LINE), Vector2(LINE, SPLIT_Y - LINE)), HudStyle.TEXT)
		canvas.draw_rect(Rect2(body + Vector2(LINE, SPLIT_Y), Vector2(MOUSE_WIDTH - LINE * 2.0, LINE)), HudStyle.TEXT)
	if _is_scroll(button):
		var arrow_at := body + Vector2(MOUSE_WIDTH + ARROW_GAP, ARROW_Y)
		_draw_arrow(canvas, arrow_at, button == MOUSE_BUTTON_WHEEL_UP)


## The unlit one stays visible but dim, so front and back can be told apart.
static func _draw_side(canvas: CanvasItem, at: Vector2, lit: bool) -> void:
	var color := HudStyle.ACCENT if lit else HudStyle.TEXT_DIM
	var out := SIDE_WIDTH if lit else LINE
	canvas.draw_rect(Rect2(at + Vector2(SIDE_WIDTH - out, 0.0), Vector2(out, SIDE_HEIGHT)), color)


## Built from pixel rows, as a polygon this small has ragged edges.
static func _draw_arrow(canvas: CanvasItem, at: Vector2, up: bool) -> void:
	for row: int in ARROW_ROWS:
		var inset := float(ARROW_ROWS - 1 - row if up else row)
		var strip := Rect2(at + Vector2(inset, row), Vector2(ARROW_WIDTH - inset * 2.0, 1.0))
		canvas.draw_rect(strip, HudStyle.ACCENT)


static func _is_side(button: MouseButton) -> bool:
	return button == MOUSE_BUTTON_XBUTTON1 or button == MOUSE_BUTTON_XBUTTON2


static func _is_scroll(button: MouseButton) -> bool:
	return button == MOUSE_BUTTON_WHEEL_UP or button == MOUSE_BUTTON_WHEEL_DOWN


## Bindings made by physical key leave keycode empty.
static func _key_name(key: InputEventKey) -> String:
	var code := key.keycode if key.keycode != KEY_NONE else key.physical_keycode
	return OS.get_keycode_string(code).to_upper()
