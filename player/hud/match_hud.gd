class_name MatchHud
extends Control

## Top centre: your team's score against the other team's (each the sum of its
## players' points, SeedLayout.team_of), and how many build points
## you have left (BuildWorld.quota_left). While waiting to respawn, a big countdown
## sits with its number in the middle of the screen (over the black wipe), in a
## bold condensed display font. Owning peer only; it only reads state and never sends RPCs.

const TOP_MARGIN := 14.0
const COUNTDOWN_SIZE := 96
const COUNTDOWN_OUTLINE := 6
const COUNTDOWN_TITLE_SIZE := 14
const COUNTDOWN_TITLE_SPACING := 6
## Gap (pixels) between "RESPAWNING IN" and the top of the digit.
const COUNTDOWN_GAP := 18.0
## A digit's height as a share of the font size, so the digit itself (not the
## label's box, which has room for descenders) is what gets centred.
const DIGIT_HEIGHT := 0.7
## "STUNNED" sits this far (pixels) under the screen's centre while stunned.
const STUN_OFFSET := 46.0
const STUN_SIZE := 14

var _panel: PanelContainer
var _score: Label
var _builds: Label
var _countdown_title: Label
var _countdown_number: Label
var _stunned: Label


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
	_builds = HudStyle.caps(10)
	_builds.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(_builds)
	add_child(_panel)
	_countdown_title = HudStyle.label(COUNTDOWN_TITLE_SIZE, HudStyle.TEXT, HudStyle.SEMIBOLD, COUNTDOWN_TITLE_SPACING)
	_countdown_title.text = "RESPAWNING IN"
	_countdown_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_countdown_title)
	_countdown_number = HudStyle.label(COUNTDOWN_SIZE, HudStyle.ACCENT)
	_countdown_number.add_theme_font_override("font", HudStyle.display_font())
	_countdown_number.add_theme_color_override("font_outline_color", HudStyle.SHADOW)
	_countdown_number.add_theme_constant_override("outline_size", COUNTDOWN_OUTLINE)
	_countdown_number.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_countdown_number)
	_stunned = HudStyle.label(STUN_SIZE, HudStyle.WARN, HudStyle.SEMIBOLD, COUNTDOWN_TITLE_SPACING)
	_stunned.text = "STUNNED"
	_stunned.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_stunned)


## Call once per frame.
func update(me: Player) -> void:
	var ours := 0
	var theirs := 0
	for p: Player in get_tree().get_nodes_in_group("players"):
		if MeleeHitArea.is_teammate(p, me):
			ours += p.points
		else:
			theirs += p.points
	_score.text = "%d : %d" % [ours, theirs]
	var left := BuildWorld.of(get_tree()).quota_left(str(me.name).to_int())
	_builds.text = "BUILD POINTS  %d / %d" % [left, BuildWorld.player_share()]
	_builds.add_theme_color_override("font_color", HudStyle.DANGER if left == 0 else HudStyle.TEXT_DIM)
	_stunned.visible = me.is_stunned()
	if _stunned.visible:
		_stunned.size = _stunned.get_combined_minimum_size()
		_stunned.position = Vector2((size.x - _stunned.size.x) * 0.5, size.y * 0.5 + STUN_OFFSET)
	var waiting := me.movement.respawn_left > 0.0
	_countdown_title.visible = waiting
	_countdown_number.visible = waiting
	if waiting:
		_countdown_number.text = str(ceili(me.movement.respawn_left))
		_place_countdown()


# The digit's middle sits on the screen's middle; the title sits above it.
func _place_countdown() -> void:
	_countdown_number.size = _countdown_number.get_combined_minimum_size()
	_countdown_title.size = _countdown_title.get_combined_minimum_size()
	var font := _countdown_number.get_theme_font("font")
	var digit_top := font.get_ascent(COUNTDOWN_SIZE) - COUNTDOWN_SIZE * DIGIT_HEIGHT
	var number_top := size.y * 0.5 - font.get_ascent(COUNTDOWN_SIZE) + COUNTDOWN_SIZE * DIGIT_HEIGHT * 0.5
	_countdown_number.position = Vector2((size.x - _countdown_number.size.x) * 0.5, number_top)
	var title_top := number_top + digit_top - COUNTDOWN_GAP - _countdown_title.size.y
	_countdown_title.position = Vector2((size.x - _countdown_title.size.x) * 0.5, title_top)
