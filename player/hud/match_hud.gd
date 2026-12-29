class_name MatchHud
extends Control

## Top centre: your team's score against the other team's (each the sum of its
## players' points, SeedLayout.team_of). While waiting to respawn, a big countdown
## sits with its number in the middle of the screen (over the black wipe), in a
## bold display font. Owning peer only; it only reads state and never sends RPCs.

const TOP_MARGIN := 14.0
## Seconds a new point stays in the scoring team's colour.
const SCORED_TIME := 2.5
const COUNTDOWN_SIZE := 96
const COUNTDOWN_OUTLINE := 6
## A digit's height as a share of the font size, so the digit itself (not the
## label's box, which has room for descenders) is what gets centred.
const DIGIT_HEIGHT := 0.7

var _panel: PanelContainer
var _score: Label
var _shown := Vector2i(-1, -1)
var _flash: Tween
var _countdown_number: Label


func _init() -> void:
	name = "MatchHud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_panel = HudStyle.panel()
	_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_panel.offset_top = TOP_MARGIN
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_panel.add_child(box)
	_score = HudStyle.label(24, HudStyle.TEXT, HudStyle.SEMIBOLD, 1)
	_score.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_score)
	add_child(_panel)
	_countdown_number = HudStyle.label(COUNTDOWN_SIZE, HudStyle.ACCENT)
	_countdown_number.add_theme_font_override("font", HudStyle.display_font())
	_countdown_number.add_theme_color_override("font_outline_color", HudStyle.SHADOW)
	_countdown_number.add_theme_constant_override("outline_size", COUNTDOWN_OUTLINE)
	_countdown_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_countdown_number)


## Call once per frame. `show_countdown` is false while something else has the
## middle of the screen (the buy screen, which counts down itself, or the winner).
func update(me: Player, show_countdown: bool) -> void:
	var ours := 0
	var theirs := 0
	for p: Player in get_tree().get_nodes_in_group("players"):
		if MeleeHitArea.is_teammate(p, me):
			ours += p.points
		else:
			theirs += p.points
	_show_score(Vector2i(ours, theirs))
	var waiting := show_countdown and me.movement.respawn_left > 0.0
	_countdown_number.visible = waiting
	if waiting:
		_countdown_number.text = str(ceili(me.movement.respawn_left))
		_place_countdown()


# A point lights the score up in the colour of the team that made it (x is ours).
func _show_score(now: Vector2i) -> void:
	if now == _shown:
		return
	var ours_up := now.x > _shown.x
	var scored := _shown.x >= 0 and (ours_up or now.y > _shown.y)
	_shown = now
	_score.text = "%d : %d" % [now.x, now.y]
	if _flash:
		_flash.kill()
	_score.modulate = Color.WHITE
	if scored:
		_score.modulate = HudStyle.ACCENT if ours_up else HudStyle.DANGER
		_flash = create_tween()
		_flash.tween_interval(SCORED_TIME)
		_flash.tween_property(_score, "modulate", Color.WHITE, 0.4)


# The digit's middle sits on the screen's middle.
func _place_countdown() -> void:
	_countdown_number.size = _countdown_number.get_combined_minimum_size()
	var font := _countdown_number.get_theme_font("font")
	var number_top := size.y * 0.5 - font.get_ascent(COUNTDOWN_SIZE) + COUNTDOWN_SIZE * DIGIT_HEIGHT * 0.5
	_countdown_number.position = Vector2((size.x - _countdown_number.size.x) * 0.5, number_top)
