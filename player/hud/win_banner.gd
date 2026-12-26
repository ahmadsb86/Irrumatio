class_name WinBanner
extends Control

## VICTORY (mint) or DEFEAT (red) across the middle of the screen from the
## moment a team wins until the next match clears it. Drawn over the black
## respawn wipe. Owning peer only; it only shows what it is told.

const WIN_TEXT := "VICTORY"
const LOSE_TEXT := "DEFEAT"
## Font size as a share of the window's height.
const TEXT_SHARE := 0.2
const OUTLINE_SHARE := 0.05
## A capital's height as a share of the font size, to centre the letters themselves.
const CAPITAL := 0.72
const IN_TIME := 0.25
const OUT_TIME := 0.15
## It lands from this much bigger.
const START_SCALE := 1.18

var _shown := false
var _won := false
var _tween: Tween


func _init() -> void:
	name = "WinBanner"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	modulate.a = 0.0
	visible = false
	resized.connect(queue_redraw)


## Call every frame: the winning team or MatchRules.NO_TEAM, and your own team.
func update(winner: int, my_team: int) -> void:
	var show_now := winner != MatchRules.NO_TEAM
	if show_now == _shown:
		return
	_shown = show_now
	if _tween:
		_tween.kill()
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	if show_now:
		_won = winner == my_team
		visible = true
		pivot_offset = size * 0.5
		scale = Vector2.ONE * START_SCALE
		_tween.tween_property(self, "modulate:a", 1.0, IN_TIME)
		_tween.tween_property(self, "scale", Vector2.ONE, IN_TIME)
		queue_redraw()
	else:
		_tween.tween_property(self, "modulate:a", 0.0, OUT_TIME)
		_tween.chain().tween_callback(hide)


func is_shown() -> bool:
	return _shown


func text() -> String:
	return WIN_TEXT if _won else LOSE_TEXT


func _draw() -> void:
	var font := HudStyle.display_font()
	var font_size := roundi(size.y * TEXT_SHARE)
	var width := font.get_string_size(text(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	var at := Vector2((size.x - width) * 0.5, (size.y + font_size * CAPITAL) * 0.5).round()
	var outline := roundi(font_size * OUTLINE_SHARE)
	draw_string_outline(font, at, text(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, outline, HudStyle.SHADOW)
	var color := HudStyle.ACCENT if _won else HudStyle.DANGER
	draw_string(font, at, text(), HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
