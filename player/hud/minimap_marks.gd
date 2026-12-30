class_name MinimapMarks
extends Node2D

## What moves over the minimap: both flags and the arrow that is you. Each is drawn once
## and then only moved. They are Node2Ds because a Control snaps to whole pixels. Owning
## peer only; it only draws.

## The arrow, pointing right: tip, back corner, notch, back corner.
const ARROW: Array[Vector2] = [Vector2(9.5, 0), Vector2(-6.5, -6.5), Vector2(-3, 0), Vector2(-6.5, 6.5)]
const ARROW_RIM := 1.5
const ARROW_RIM_COLOR := Color(0.05, 0.03, 0.09)
## A flag's size in pixels; its pole's foot stands on its spot.
const FLAG_SIZE := 22.0
## How far its cloth reaches right of the foot.
const FLAG_REACH := 14.0
const INSET := Vector2.ONE * Minimap.PADDING

var _my_team := 0
var _flags: Array[Node2D] = []
var _arrow: Node2D


func _init() -> void:
	for team in MatchRules.TEAMS:
		_flags.append(_mark(_draw_flag.bind(team)))
	_arrow = _mark(_draw_arrow)


## Draws them again: the panel is another size on screen, or we play for another team.
func redraw(my_team: int) -> void:
	_my_team = my_team
	for flag in _flags:
		flag.queue_redraw()
	_arrow.queue_redraw()


func place_flags(map: Minimap, state: MatchState) -> void:
	for team in MatchRules.TEAMS:
		var at := state.flag_position[team]
		if state.flag_state[team] == MatchState.Flag.CARRIED:
			for node: Node in state.get_tree().get_nodes_in_group("players"):
				if str(node.name).to_int() == state.flag_carrier[team]:
					at = (node as Node3D).global_position
		var foot := map.to_panel(TeleportRules.flat(at))
		_flags[team].position = foot.clamp(
			INSET + Vector2(0, FLAG_SIZE), Minimap.PANEL_SIZE - INSET - Vector2(FLAG_REACH, 0)
		)


## Held at the edge while you are off the map.
func place_arrow(map: Minimap, at: Vector2, facing: Vector2) -> void:
	var spot := map.to_panel(at).clamp(INSET, Minimap.PANEL_SIZE - INSET)
	_arrow.transform = Transform2D((facing * map.turn()).angle(), spot)


# The pole's foot is at the mark's origin.
func _draw_flag(team: int) -> void:
	var origin := -Vector2(FlagModel.GLYPH_POLE_FOOT.x, -FlagModel.GLYPH_POLE_FOOT.y) * FLAG_SIZE
	var cloth := PackedVector2Array()
	for point in FlagModel.GLYPH_CLOTH:
		cloth.append(origin + Vector2(point.x, -point.y) * FLAG_SIZE)
	HudStyle.draw_shape(_flags[team], cloth, MatchView.team_color(team, _my_team))
	var top := origin + Vector2(FlagModel.GLYPH_POLE_TOP.x, -FlagModel.GLYPH_POLE_TOP.y) * FLAG_SIZE
	_flags[team].draw_line(top, Vector2.ZERO, Color.WHITE, 2.0, true)


func _draw_arrow() -> void:
	for rim: bool in [true, false]:
		var points := PackedVector2Array()
		for corner in ARROW:
			points.append(corner * (ARROW_RIM if rim else 1.0))
		HudStyle.draw_shape(_arrow, points, ARROW_RIM_COLOR if rim else Color.WHITE)


func _mark(draw_it: Callable) -> Node2D:
	var mark := Node2D.new()
	mark.draw.connect(draw_it)
	add_child(mark)
	return mark
