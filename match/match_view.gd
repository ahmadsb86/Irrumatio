class_name MatchView
extends Node3D

## Shows the match in the world: both teams' flags (FlagStand), the mark on
## whoever carries one (CarrierMarker) and the mint tiles (MintTileFx). One per
## machine at /root/MatchView, on every peer; it only reads MatchState, BuildWorld
## and the players, and never sends RPCs. Colours are the viewer's: own team mint,
## the other team red.
##
## It compares what it shows with the state every frame rather than trusting
## signals alone, because the things it dresses come and go by themselves: a
## snapshot rebuilds the mint pieces, and a carrier's node can arrive after the news
## that it carries.

const NODE_NAME := "MatchView"
const NOBODY := 0

## By the team the flag belongs to: the one in the middle of its row, or where it was dropped...
var stands: Array[FlagStand] = []
## ...and the others of its row, there only while the flag is home.
var row_stands: Array[Array] = []
var markers: Array[CarrierMarker] = []
## Mint cell -> its MintTileFx. Untyped: the effects die with their pieces, and
## typed dictionaries raise errors on freed values.
var mint_fx: Dictionary = {}

var _state: MatchState
var _my_team := MatchRules.NO_TEAM
## By flag: the instance id of the body its marker is on (0 = none).
var _marked: Array[int] = [NOBODY, NOBODY]
## The builds the mints were last dressed in, and their version: mint pieces come and go
## only with it.
var _dressed_world: BuildWorld
var _dressed_version := -1


## This machine's MatchView, created on first use.
static func of(tree: SceneTree) -> MatchView:
	var view := tree.root.get_node_or_null(NODE_NAME) as MatchView
	if view == null or view.is_queued_for_deletion():
		if view:
			view.name = NODE_NAME + "_old"  # free the name for the new one
		view = MatchView.new()
		view.name = NODE_NAME
		view._state = MatchState.of(tree)
		tree.root.add_child(view)
	return view


## How a team's things look on this machine.
static func team_color(team: int, my_team: int) -> Color:
	return HudStyle.ACCENT if team == my_team else HudStyle.DANGER


func _ready() -> void:
	for team in MatchRules.TEAMS:
		var stand := FlagStand.new()
		add_child(stand)
		stands.append(stand)
		var others: Array[FlagStand] = []
		for cell in SeedLayout.flag_cells(team):
			if cell != MatchRules.flag_home(team):
				var other := FlagStand.new()
				add_child(other)
				others.append(other)
		row_stands.append(others)
		var marker := CarrierMarker.new()
		add_child(marker)
		markers.append(marker)
	_state.mint_changed.connect(_color_mint)
	_state.mint_paid.connect(_on_mint_paid)
	refresh()


func _process(_delta: float) -> void:
	refresh()


## Brings everything shown in line with the state. Cheap when nothing changed.
func refresh() -> void:
	if is_queued_for_deletion() or not is_instance_valid(_state):
		return  # the match is being torn down
	var peer := multiplayer.multiplayer_peer
	if peer == null or peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
		return  # the host left: no telling which team we are
	var team_now := SeedLayout.team_of(multiplayer.get_unique_id())
	var recolor := team_now != _my_team
	_my_team = team_now
	for team in MatchRules.TEAMS:
		if recolor:
			stands[team].set_color(team_color(team, _my_team))
			for stand: FlagStand in row_stands[team]:
				stand.set_color(team_color(team, _my_team))
			_unmark(team)
		_show_flag(team)
		_mark_carrier(team)
	var world := get_tree().root.get_node_or_null(BuildWorld.NODE_NAME) as BuildWorld
	if world and world == _dressed_world and world.version == _dressed_version and not recolor:
		return
	_dressed_world = world
	_dressed_version = world.version if world else -1
	for cell: Vector3 in _state.mint_owner:
		_dress_mint(cell, world)
		if recolor:
			_color_mint(cell)


func _show_flag(team: int) -> void:
	var stand := stands[team]
	match _state.flag_state[team]:
		MatchState.Flag.HOME:
			stand.show_home(_state.flag_position[team])
		MatchState.Flag.DROPPED:
			stand.show_dropped(_state.flag_position[team])
			stand.set_return_share(_state.flag_return_left[team] / MatchRules.FLAG_RETURN_TIME)
		_:
			stand.hide_flag()
	var at_home := _state.flag_state[team] == MatchState.Flag.HOME
	var i := 0
	for cell in SeedLayout.flag_cells(team):
		if cell == MatchRules.flag_home(team):
			continue
		var other: FlagStand = row_stands[team][i]
		i += 1
		if at_home:
			other.show_home(cell)
		else:
			other.hide_flag()


# Your own body is never marked: you can't see it, and the HUD tells you.
func _mark_carrier(team: int) -> void:
	var body: Node3D = null
	var peer := _state.flag_carrier[team]
	if _state.flag_state[team] == MatchState.Flag.CARRIED and peer != multiplayer.get_unique_id():
		body = _body_of(peer)
	var id := body.get_instance_id() if body else NOBODY
	if id == _marked[team]:
		return
	_unmark(team)
	if body:
		var its_team := SeedLayout.team_of(peer)
		markers[team].attach(body, team_color(team, _my_team), team_color(its_team, _my_team))
		_marked[team] = id


func _unmark(team: int) -> void:
	markers[team].detach()
	_marked[team] = NOBODY


func _body_of(peer: int) -> Node3D:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if str(node.name).to_int() == peer and not node.is_queued_for_deletion():
			return (node as Player).body_mesh
	return null


# Puts the mint look on the piece now in this cell, unless it has it already.
func _dress_mint(cell: Vector3, world: BuildWorld) -> void:
	var piece := world.piece_at(cell) as Floor if world else null
	var fx: Variant = mint_fx.get(cell)
	if is_instance_valid(fx) and piece and (fx as Node).get_parent() == piece:
		return
	mint_fx.erase(cell)
	if piece:
		mint_fx[cell] = MintTileFx.dress(piece)
		_color_mint(cell)


func _color_mint(cell: Vector3) -> void:
	var fx: Variant = mint_fx.get(cell)
	if not is_instance_valid(fx):
		return
	var team := _state.mint_owner[cell]
	var held := team != MatchRules.NO_TEAM
	(fx as MintTileFx).set_owner_color(team_color(team, _my_team) if held else null)


func _on_mint_paid(cell: Vector3) -> void:
	var fx: Variant = mint_fx.get(cell)
	if is_instance_valid(fx) and _state.mint_owner[cell] != MatchRules.NO_TEAM:
		(fx as MintTileFx).pulse()
