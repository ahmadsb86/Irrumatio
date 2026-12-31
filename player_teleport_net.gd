class_name PlayerTeleportNet
extends PlayerImpulseNet

## The teleport pieces' networking: placing one, picking one of your own back
## up, and sharing the board. Player (player.gd) extends this, so these RPCs
## live on the same player node, and every peer runs it; see CLAUDE.md rule 1.
##
## The owner asks (request_place_teleport / request_lift_teleport); the server
## checks the sender, the stun, the reach and TeleportWorld.can_place, and tells
## every peer (place_teleport / lift_teleport). Pieces in
## stock are told only to their owner (set_teleport_stock). They are kept
## through deaths, for the whole match. Going through a link needs no RPC: the
## owning peer moves its own player (TeleportStep).
##
## Capturing an opponent's piece: the owner only says whether it holds the key
## (request_capture). The server finds the piece from the position it knows, tells every
## peer when a capture starts or stops (set_capture) and, after TeleportRules.CAPTURE_TIME, whose
## the piece is now (take_teleport). Letting go, walking off, a stun or a death ends it.

## Seconds between two flashes of a piece being captured.
const CONTEST_BEAT := 0.5

## Server and owning peer: bought pieces not on the board now.
var teleport_stock: Array[TeleportPiece] = []
## Every peer: the piece this player is capturing (its cell, or NOWHERE) and for how long.
var capture_cell := TeleportPiece.NOWHERE
var capture_time := 0.0
## Owning peer: what it last told the server. Server: what it was told.
var capture_held := false


## Owning peer: put the piece in hand on the floor under the crosshair (Player).
func _place_teleport() -> void:
	pass


## Owning peer: pick up the own piece under the crosshair (Player).
func _lift_teleport() -> void:
	pass


## Teleport kind -> how many this player has, placed or in stock.
func teleports_owned() -> Dictionary[String, int]:
	var out := _stock_counts()
	for kind in TeleportPiece.KINDS:
		out[kind] += TeleportWorld.of(get_tree()).count_of(str(name).to_int(), kind)
	return out


@rpc("any_peer", "call_local", "reliable")
func request_place_teleport(kind: String, cell: Vector3) -> void:
	if not _server_can_move_teleports(cell):
		return
	cell = BuildWorld.cell_of(cell)
	var world := TeleportWorld.of(get_tree())
	var piece := TeleportRules.pick(teleport_stock, kind)
	if piece == null or not world.can_place(cell, str(name).to_int(), BuildWorld.of(get_tree())):
		return
	teleport_stock.erase(piece)
	piece.cell = cell
	place_teleport.rpc(piece.to_data())
	_share_teleport_stock()


@rpc("any_peer", "call_local", "reliable")
func request_lift_teleport(cell: Vector3) -> void:
	if not _server_can_move_teleports(cell):
		return
	cell = BuildWorld.cell_of(cell)
	var world := TeleportWorld.of(get_tree())
	if not world.has_piece(cell) or world.pieces[cell].builder != str(name).to_int():
		return
	teleport_stock.append(world.pieces[cell].copy())
	lift_teleport.rpc(cell)
	_share_teleport_stock()


## Owning peer: tells the server when the capture key goes down or up.
func _hold_capture(held: bool) -> void:
	if held != capture_held:
		capture_held = held
		request_capture.rpc_id(1, held)


@rpc("any_peer", "call_local", "reliable")
func request_capture(held: bool) -> void:
	if multiplayer.is_server() and _sender_owns_me():
		capture_held = held


## Every peer, every physics frame. Only the server decides; the others count along to show it.
func _tick_capture(delta: float) -> void:
	if multiplayer.is_server():
		_server_aim_capture()
	if capture_cell == TeleportPiece.NOWHERE:
		return
	var beat := floori(capture_time / CONTEST_BEAT)
	capture_time += delta
	if floori(capture_time / CONTEST_BEAT) != beat:
		TeleportWorld.of(get_tree()).contested.emit(capture_cell)
	if multiplayer.is_server() and capture_time >= TeleportRules.CAPTURE_TIME:
		_server_take_teleport(capture_cell)


## Server: which piece this player is capturing now, told to everyone when it changes.
func _server_aim_capture() -> void:
	var cell := TeleportPiece.NOWHERE
	if capture_held and _server_can_act() and not respawn_pending:
		var pieces := TeleportWorld.of(get_tree()).all()
		var team := SeedLayout.team_of(str(name).to_int())
		var target := TeleportRules.capture_target(pieces, team, _server_position(), capture_cell)
		if target:
			cell = target.cell
	if cell != capture_cell:
		set_capture.rpc(cell)


func _server_take_teleport(cell: Vector3) -> void:
	take_teleport.rpc(cell)
	set_capture.rpc(TeleportPiece.NOWHERE)
	# Whose piece it was and is: what they own changed, and with it what they can hold and buy.
	for node: Node in get_tree().get_nodes_in_group("players"):
		(node as PlayerTeleportNet)._share_teleport_stock()


@rpc("authority", "call_local", "reliable")
func set_capture(cell: Vector3) -> void:
	capture_cell = cell
	capture_time = 0.0


## The piece on `cell` is this player's from now on.
@rpc("authority", "call_local", "reliable")
func take_teleport(cell: Vector3) -> void:
	TeleportWorld.of(get_tree()).hand_over(cell, str(name).to_int())


## Server: the sender may place or pick up a piece at `cell` now.
func _server_can_move_teleports(cell: Vector3) -> bool:
	if not multiplayer.is_server() or not _sender_owns_me() or not _server_can_act() or respawn_pending:
		return false
	return cell.is_finite() and global_position.distance_to(cell) <= SERVER_REACH + BUILD_REACH_SLACK


## Server only: hands over bought pieces (kind -> count), at a spawn.
func _server_stock_teleports(bought: Dictionary) -> void:
	for kind in TeleportPiece.KINDS:
		for i in ShopRules.pending_count(bought, kind):
			var id := TeleportWorld.of(get_tree()).take_id()
			teleport_stock.append(TeleportPiece.make(id, kind, str(name).to_int()))
	_share_teleport_stock()


## Server only: a new match, nothing owned.
func _server_clear_teleport_stock() -> void:
	teleport_stock.clear()
	_share_teleport_stock()


func _share_teleport_stock() -> void:
	set_teleport_stock.rpc_id(synchronizer.get_multiplayer_authority(), _to_data(teleport_stock))


@rpc("authority", "call_local", "reliable")
func place_teleport(data: Array) -> void:
	TeleportWorld.of(get_tree()).place(TeleportPiece.from_data(data))


@rpc("authority", "call_local", "reliable")
func lift_teleport(cell: Vector3) -> void:
	TeleportWorld.of(get_tree()).lift(cell)


## The whole board: empty at a match's start, or as it stands for a joining client.
@rpc("authority", "call_local", "reliable")
func set_teleports(data: Array) -> void:
	TeleportWorld.of(get_tree()).set_all(_from_data(data))


@rpc("authority", "call_local", "reliable")
func set_teleport_stock(data: Array) -> void:
	teleport_stock = _from_data(data)
	var items := _held_items_or_null()
	if items:
		items.set_teleports(_stock_counts(), teleports_owned())


func _stock_counts() -> Dictionary[String, int]:
	var out: Dictionary[String, int] = {}
	for kind in TeleportPiece.KINDS:
		out[kind] = 0
	for piece in teleport_stock:
		out[piece.kind] += 1
	return out


static func _to_data(pieces: Array[TeleportPiece]) -> Array:
	return pieces.map(func(piece: TeleportPiece) -> Array: return piece.to_data())


static func _from_data(data: Array) -> Array[TeleportPiece]:
	var out: Array[TeleportPiece] = []
	for one: Array in data:
		out.append(TeleportPiece.from_data(one))
	return out
