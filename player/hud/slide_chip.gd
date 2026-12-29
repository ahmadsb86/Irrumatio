class_name SlideChip
extends Control

## Over the speedometer once the slide is bought: its key, its name and a bar
## that fills until it can be used again. Owning peer only; it only reads SlideMove.

const PANEL_SIZE := Vector2(Speedometer.PANEL_SIZE.x, 26)
const GAP := 6.0
const PAD := 12.0
const BAR_HEIGHT := 2.0
const WAITING := 0.45

var _ready_share := -1.0
var _labels: Array[Label] = []


func _init() -> void:
	name = "SlideChip"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false


func _ready() -> void:
	material = HudStyle.glass_material()
	for text: String in ["SLIDE", OS.get_keycode_string(SlideMove.KEY).to_upper()]:
		var label := HudStyle.caps(10, HudStyle.TEXT)
		label.text = text
		add_child(label)
		_labels.append(label)
	resized.connect(_layout)
	_layout()


## Call once per frame.
func update(slide: SlideMove) -> void:
	visible = slide.owned
	if slide.readiness() == _ready_share:
		return
	_ready_share = slide.readiness()
	for label in _labels:
		label.modulate.a = 1.0 if _ready_share >= 1.0 else WAITING
	queue_redraw()


func _panel() -> Rect2:
	var bottom := size.y - Speedometer.BOTTOM_MARGIN - Speedometer.PANEL_SIZE.y - GAP
	return Rect2(Vector2(size.x * 0.5 + Speedometer.RIGHT_OF_CENTRE, bottom - PANEL_SIZE.y), PANEL_SIZE)


func _layout() -> void:
	var panel := _panel()
	_labels[0].position = panel.position + Vector2(PAD, 5)
	_labels[1].position = Vector2(panel.end.x - PAD - _labels[1].get_combined_minimum_size().x, panel.position.y + 5)
	queue_redraw()


func _draw() -> void:
	var panel := _panel()
	HudStyle.panel_box().draw(get_canvas_item(), panel)
	var width := panel.size.x * clampf(_ready_share, 0.0, 1.0)
	draw_rect(Rect2(panel.position.x, panel.end.y - BAR_HEIGHT, width, BAR_HEIGHT), HudStyle.ACCENT)
