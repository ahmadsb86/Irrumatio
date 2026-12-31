class_name FlagFx
extends Node

## What a flag throws up when something happens to it: taken, dropped, back home, and
## biggest of all, captured. Short bursts of clay petals in the flag's colour as this
## screen's player sees it. One per machine, made by the first CarrierMarker of
## MatchView, and gone with it. It compares MatchState with what it was before, so it
## needs no news of its own; every peer, purely visual, no RPCs.

## A petal: a crumb pressed flat.
const PETAL := Vector3(0.13, 0.03, 0.085)
const CREAM := Color("#fff1dc")
const TAKEN_PETALS := 16
const DROPPED_PETALS := 12
const HOME_PETALS := 14
const CAPTURED_PETALS := 44
const CAPTURED_PUFFS := 10
## A carrier this near (metres, flat) to its own spawn as its flag goes home captured it.
const AT_HOME := 1.6
const POLE := 0.55

var _state: MatchState
var _was: Array[int] = []
var _carriers: Array[int] = []
var _places: Array[Vector3] = []


## Goes under `marker` if no marker before it in the same view has one.
static func join(marker: CarrierMarker) -> void:
	for other: Node in marker.get_parent().get_children():
		if other is CarrierMarker:
			if other == marker:
				marker.add_child(FlagFx.new())
			return


func _ready() -> void:
	_state = MatchState.of(get_tree())
	_was = _state.flag_state.duplicate()
	_carriers = _state.flag_carrier.duplicate()
	_places = _state.flag_position.duplicate()
	_state.flag_changed.connect(_on_flag_changed)


func _on_flag_changed(team: int) -> void:
	var before := _was[team]
	var now := _state.flag_state[team]
	var place := _places[team]
	var carrier := _carriers[team]
	_was[team] = now
	_carriers[team] = _state.flag_carrier[team]
	_places[team] = _state.flag_position[team]
	if now == before or not multiplayer.has_multiplayer_peer():
		return
	var color := MatchView.team_color(team, SeedLayout.team_of(multiplayer.get_unique_id()))
	match now:
		MatchState.Flag.CARRIED:
			# Where the flag stood, not on the body: that may be the one at this screen.
			if before == MatchState.Flag.HOME:
				place = _nearest_floor(team, _places[team])
			_burst(place, color, TAKEN_PETALS, 2.6, 0.55)
		MatchState.Flag.DROPPED:
			_burst(_places[team], color, DROPPED_PETALS, 1.5, 0.45)
		MatchState.Flag.HOME:
			var goal := MatchRules.flag_home(MatchRules.other_team(team))
			if before == MatchState.Flag.CARRIED and _is_near(carrier, goal):
				_celebrate(goal, color)
			else:
				_burst(_places[team], color, HOME_PETALS, 2.0, 0.5)


# The flag floor it was taken from: the one its taker (at `taker`) stands on.
func _nearest_floor(team: int, taker: Vector3) -> Vector3:
	var best := MatchRules.flag_home(team)
	for cell in SeedLayout.flag_cells(team):
		if cell.distance_to(taker) < best.distance_to(taker):
			best = cell
	return best


func _is_near(peer: int, place: Vector3) -> bool:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if str(node.name).to_int() == peer:
			var off := (node as Node3D).global_position - place
			return Vector2(off.x, off.z).length() < AT_HOME
	return false


# Petals thrown up and out from round the pole's foot.
func _burst(place: Vector3, color: Color, count: int, speed: float, life: float) -> void:
	var petals := ClayBurst.of(ClayBurst.Kind.CRUMB)
	var made := ClayBurst.share_of(count)
	for i in made:
		var out := Vector3.RIGHT.rotated(Vector3.UP, (i + randf_range(-0.3, 0.3)) * TAU / made)
		var up := Vector3.UP * randf_range(0.8, 1.5)
		var at := out * 0.12 + Vector3.UP * randf_range(0.05, POLE)
		_add_petal(petals, place, at, (out * randf_range(0.4, 0.8) + up) * speed, life, _tone(color, i))
	petals.go(_parent(), place)


# A fountain of petals over a low ring of dust.
func _celebrate(place: Vector3, color: Color) -> void:
	var petals := ClayBurst.of(ClayBurst.Kind.CRUMB)
	for i in ClayBurst.share_of(CAPTURED_PETALS):
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * 2.4)
		var lean := sqrt(randf())
		var speed := out * lean * 2.4 + Vector3.UP * randf_range(3.6, 6.4) * (1.0 - lean * 0.35)
		_add_petal(petals, place, out * 0.15 + Vector3.UP * 0.1, speed, randf_range(0.9, 1.25), _tone(color, i))
	petals.go(_parent(), place)
	var dust := ClayBurst.of(ClayBurst.Kind.PUFF)
	for i in ClayBurst.share_of(CAPTURED_PUFFS):
		var out := Vector3.RIGHT.rotated(Vector3.UP, i * TAU / CAPTURED_PUFFS)
		dust.add(
			out * 0.2, out * 3.2 + Vector3.UP * 0.3, Vector3.ONE * randf_range(0.14, 0.22), 0.5, color.lerp(CREAM, 0.55)
		)
	dust.go(_parent(), place)


func _add_petal(petals: ClayBurst, place: Vector3, at: Vector3, speed: Vector3, life: float, color: Color) -> void:
	var under := ClayBurst.floor_under(get_tree(), place + at)
	petals.add(at, speed, PETAL * randf_range(0.8, 1.35), life * randf_range(0.8, 1.0), color, under)


# Two shades of the flag, and now and then a cream one.
func _tone(color: Color, i: int) -> Color:
	if i % 5 == 4:
		return CREAM
	return color if i % 2 == 0 else color.darkened(0.18)


# Not under the marker, which is hidden while nobody carries its flag.
func _parent() -> Node:
	return get_parent().get_parent()
