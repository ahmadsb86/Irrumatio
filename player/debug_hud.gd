class_name DebugHud
extends RefCounted

## FPS / 1% low readout, speed readout and bunny-hop counter.
## Local only: created for the player this peer controls.

const FRAME_BUFFER_SIZE := 1000
const REFRESH_EVERY_FRAMES := 30

var fps_label: Label
var speed_label: Label
var bhop_label: Label
var _frame_counter := 0
var _frame_times: Array[float] = []


func _init(hud: CanvasLayer) -> void:
	fps_label = _make_label(16, Color.WHITE)
	fps_label.position = Vector2(10, 10)
	hud.add_child(fps_label)

	speed_label = _make_centered_label(16, Color.GREEN, 22)
	hud.add_child(speed_label)

	bhop_label = _make_centered_label(14, Color.CYAN, 46)
	hud.add_child(bhop_label)


## Call once per rendered frame.
func update(delta: float, velocity: Vector3, bhop_count: int) -> void:
	_frame_times.append(delta)
	_frame_counter += 1
	if _frame_counter < REFRESH_EVERY_FRAMES:
		return
	_frame_counter = 0
	if _frame_times.size() > FRAME_BUFFER_SIZE:
		_frame_times = _frame_times.slice(_frame_times.size() - FRAME_BUFFER_SIZE)

	var sorted := _frame_times.duplicate()
	sorted.sort()
	sorted.reverse()
	var count_1pct := maxi(1, int(sorted.size() * 0.01))
	var sum_1pct := 0.0
	for i in range(count_1pct):
		sum_1pct += sorted[i]
	var count_001pct := maxi(1, int(sorted.size() * 0.0001))
	var sum_001pct := 0.0
	for i in range(count_001pct):
		sum_001pct += sorted[i]
	fps_label.text = "FPS: %d\n1%% Low: %d\n0.01%% Low: %d" % [
		roundi(1.0 / delta),
		roundi(count_1pct / sum_1pct),
		roundi(count_001pct / sum_001pct)
	]

	var h_speed := Vector2(velocity.x, velocity.z).length()
	var speed_color := Color.GREEN
	if h_speed >= 7.0:
		speed_color = Color.RED
	elif h_speed >= 3.5:
		speed_color = Color.YELLOW
	speed_label.add_theme_color_override("font_color", speed_color)
	speed_label.text = "%.1f m/s" % h_speed
	bhop_label.text = "bhop x%d" % bhop_count if bhop_count > 0 else ""


func _make_label(font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.add_theme_color_override("font_shadow_color", Color.BLACK)
	label.add_theme_constant_override("shadow_offset_x", 1)
	label.add_theme_constant_override("shadow_offset_y", 1)
	return label


# A label centred horizontally, just below the crosshair.
func _make_centered_label(font_size: int, color: Color, offset_top: float) -> Label:
	var label := _make_label(font_size, color)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.anchor_left = 0.5
	label.anchor_right = 0.5
	label.anchor_top = 0.5
	label.anchor_bottom = 0.5
	label.offset_left = -100
	label.offset_right = 100
	label.offset_top = offset_top
	label.offset_bottom = offset_top + 30
	return label
