class_name SlideChip
extends Control

## Over the speedometer while there are slides left: the shop's slide icon, its
## key, how many, and a bar that fills until the next can be used. Owning peer
## only; it only reads SlideMove.

const PANEL_SIZE := Vector2(Speedometer.PANEL_SIZE.x, 26)
const GAP := 6.0
const PAD := 12.0
const ICON_SIDE := 16.0
const BAR_HEIGHT := 2.0
const WAITING := 0.45

var _ready_share := -1.0
var _shown_left := -1
var _shown_keys := -1
var _icon := TextureRect.new()
var _key: Label
var _count: Label


func _init() -> void:
	name = "SlideChip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


func _ready() -> void:
	material = HudStyle.glass_material()
	var image := Image.new()
	image.load_svg_from_string(BuyScreen.SLIDE_ICON, ICON_SIDE / BuyCard.SVG_SIDE)
	_icon.texture = ImageTexture.create_from_image(image)
	_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_icon)
	_key = HudStyle.label(11, HudStyle.TEXT_DIM, HudStyle.SEMIBOLD)
	add_child(_key)
	_count = HudStyle.label(12, HudStyle.TEXT, HudStyle.SEMIBOLD)
	add_child(_count)
	resized.connect(_layout)
	_layout()


## Call once per frame.
func update(slide: SlideMove) -> void:
	visible = slide.left > 0
	if _shown_keys != Keybinds.version:
		_shown_keys = Keybinds.version
		_key.text = Keybinds.short_name(Keybinds.bound(SlideMove.KEY)).to_upper()
		_layout()
	if slide.readiness() == _ready_share and slide.left == _shown_left:
		return
	_ready_share = slide.readiness()
	if slide.left != _shown_left:
		_shown_left = slide.left
		_count.text = "×%d" % slide.left
		_layout()
	for part: Control in [_icon, _key, _count]:
		part.modulate.a = 1.0 if _ready_share >= 1.0 else WAITING
	queue_redraw()


func _panel() -> Rect2:
	var bottom := size.y - Speedometer.BOTTOM_MARGIN - Speedometer.PANEL_SIZE.y - GAP
	return Rect2(Vector2(size.x * 0.5 + Speedometer.RIGHT_OF_CENTRE, bottom - PANEL_SIZE.y), PANEL_SIZE)


func _layout() -> void:
	var panel := _panel()
	var middle := panel.get_center().y
	_icon.position = Vector2(panel.position.x + PAD, middle - ICON_SIDE * 0.5).round()
	var key_size := _key.get_combined_minimum_size()
	_key.position = Vector2(panel.position.x + PAD * 2.0 + ICON_SIDE, middle - key_size.y * 0.5).round()
	var count_size := _count.get_combined_minimum_size()
	_count.position = Vector2(panel.end.x - PAD - count_size.x, middle - count_size.y * 0.5).round()
	queue_redraw()


func _draw() -> void:
	var panel := _panel()
	HudStyle.panel_box().draw(get_canvas_item(), panel)
	var width := panel.size.x * clampf(_ready_share, 0.0, 1.0)
	draw_rect(Rect2(panel.position.x, panel.end.y - BAR_HEIGHT, width, BAR_HEIGHT), HudStyle.ACCENT)
