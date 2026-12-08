class_name MatchHud
extends Control

## Top centre: your score against the best opponent, and how many build slots
## are left (the shared quota). While waiting to respawn, a big countdown
## sits below it. Owning peer only; it only reads state and never sends RPCs.

const TOP_MARGIN := 14.0
const COUNTDOWN_TOP := 0.58  # share of the screen height

var _panel: PanelContainer
var _score: Label
var _builds: Label
var _countdown: Label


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
	_countdown = HudStyle.label(44, HudStyle.ACCENT, HudStyle.SEMIBOLD, 2)
	_countdown.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	add_child(_countdown)


## Call once per frame.
func update(me: Player) -> void:
	var best_opponent := 0
	for other: Player in get_tree().get_nodes_in_group("players"):
		if other != me:
			best_opponent = maxi(best_opponent, other.points)
	_score.text = "%d : %d" % [me.points, best_opponent]
	var left := BuildWorld.of(get_tree()).quota_left(str(me.name).to_int())
	_builds.text = "BUILDS LEFT  %d / %d" % [left, BuildWorld.build_quota]
	_builds.add_theme_color_override("font_color", HudStyle.DANGER if left == 0 else HudStyle.TEXT_DIM)
	var waiting := me.movement.respawn_left > 0.0
	_countdown.visible = waiting
	if waiting:
		_countdown.text = "RESPAWN  %d" % ceili(me.movement.respawn_left)
		_countdown.position = Vector2((size.x - _countdown.size.x) * 0.5, size.y * COUNTDOWN_TOP)
