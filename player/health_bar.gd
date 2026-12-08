class_name HealthBar
extends Control

## The local player's health along the bottom of the screen. Owning peer only;
## it only shows PlayerHealth.current, which the server sets.

const BAR_SIZE := Vector2(260, 16)
const BOTTOM_MARGIN := 28.0
const BACK_COLOR := Color(0.0, 0.0, 0.0, 0.5)
const FULL_COLOR := Color(0.25, 0.85, 0.3)
const EMPTY_COLOR := Color(0.9, 0.15, 0.1)
const FONT_SIZE := 13

var _shown := -1.0


func _init() -> void:
	name = "HealthBar"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


## Call once per frame; redraws only when the value changed.
func update(health: float) -> void:
	if not is_equal_approx(health, _shown):
		_shown = health
		queue_redraw()


func _draw() -> void:
	var share := clampf(_shown / PlayerHealth.MAX_HEALTH, 0.0, 1.0)
	var origin := Vector2((size.x - BAR_SIZE.x) * 0.5, size.y - BOTTOM_MARGIN - BAR_SIZE.y)
	draw_rect(Rect2(origin, BAR_SIZE), BACK_COLOR)
	draw_rect(Rect2(origin, Vector2(BAR_SIZE.x * share, BAR_SIZE.y)), EMPTY_COLOR.lerp(FULL_COLOR, share))
	var label := str(ceili(_shown))
	var font := get_theme_default_font()
	var text_size := font.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE)
	var text_pos := origin + Vector2((BAR_SIZE.x - text_size.x) * 0.5, BAR_SIZE.y - 3.0)
	draw_string(font, text_pos, label, HORIZONTAL_ALIGNMENT_LEFT, -1, FONT_SIZE, Color.WHITE)
