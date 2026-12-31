class_name TeleportView
extends Node3D

## Shows the teleport pieces and their links in the world (TeleportMarker,
## TeleportBeam). One per machine at /root/TeleportView; it only reads
## TeleportWorld and never sends RPCs. Colours are the viewer's: own team mint,
## the other team red.

const NODE_NAME := "TeleportView"

## Piece id -> its marker, and the cell it was drawn on.
var tiles: Dictionary[int, TeleportMarker] = {}
var _cells: Dictionary[int, Vector3] = {}
## Piece id -> the team it was drawn for.
var _teams: Dictionary[int, int] = {}
## Link key and ends -> its beam.
var beams: Dictionary[String, TeleportBeam] = {}

var _world: TeleportWorld


## This machine's TeleportView, created on first use.
static func of(tree: SceneTree) -> TeleportView:
	var view := tree.root.get_node_or_null(NODE_NAME) as TeleportView
	if view == null or view.is_queued_for_deletion():
		if view:
			view.name = NODE_NAME + "_old"  # free the name for the new one
		view = TeleportView.new()
		view.name = NODE_NAME
		view._world = TeleportWorld.of(tree)
		tree.root.add_child(view)
	return view


func _ready() -> void:
	_world.changed.connect(refresh)
	_world.hopped.connect(_on_hopped)
	_world.contested.connect(_on_contested)
	add_child(SpawnBanMarks.new())
	refresh()


## Brings everything shown in line with the pieces.
func refresh() -> void:
	if is_queued_for_deletion() or not multiplayer.has_multiplayer_peer():
		return  # the game is being torn down
	var my_team := SeedLayout.team_of(multiplayer.get_unique_id())
	var linked: Dictionary[int, bool] = {}
	for link in _world.live:
		linked[link.a.id] = true
		linked[link.b.id] = true
	var seen: Dictionary[int, bool] = {}
	for piece in _world.all():
		seen[piece.id] = true
		if _cells.get(piece.id, TeleportPiece.NOWHERE) != piece.cell or _teams[piece.id] != piece.team():
			_drop_tile(piece.id)
			var tile := TeleportMarker.make(piece.kind, MatchView.team_color(piece.team(), my_team))
			tile.position = piece.cell
			add_child(tile)
			tile.pop_in()
			tiles[piece.id] = tile
			_cells[piece.id] = piece.cell
			_teams[piece.id] = piece.team()
		tiles[piece.id].set_look(linked.has(piece.id))
	for id: int in tiles.keys():
		if not seen.has(id):
			_drop_tile(id)
	_refresh_beams(my_team)


func _refresh_beams(my_team: int) -> void:
	var wanted: Dictionary[String, bool] = {}
	for link in _world.live:
		var key := _beam_key(link)
		wanted[key] = true
		if beams.has(key):
			continue
		var from := TeleportMarker.tip_of(link.a.cell)
		var to := TeleportMarker.tip_of(link.b.cell)
		var beam := TeleportBeam.make(from, to, MatchView.team_color(link.team(), my_team))
		add_child(beam)
		beams[key] = beam
		beam.flash()
	for key: String in beams.keys():
		if not wanted.has(key):
			beams[key].queue_free()
			beams.erase(key)


func _beam_key(link: TeleportLink) -> String:
	return "%s %s %s %d" % [link.key(), link.a.cell, link.b.cell, link.team()]


func _drop_tile(id: int) -> void:
	if tiles.has(id):
		tiles[id].queue_free()
		tiles.erase(id)
		_cells.erase(id)
		_teams.erase(id)


func _on_contested(cell: Vector3) -> void:
	if _world.pieces.has(cell) and tiles.has(_world.pieces[cell].id):
		tiles[_world.pieces[cell].id].flash()


func _on_hopped(link: TeleportLink) -> void:
	if link == null:
		return
	for piece: TeleportPiece in [link.a, link.b]:
		if tiles.has(piece.id):
			tiles[piece.id].flash()
	var key := _beam_key(link)
	if beams.has(key):
		beams[key].flash()
