class_name PlayerTeleportNet
extends PlayerImpulseNet

## The teleport pieces' networking: placing one, picking one of your own back
## up, and sharing the board. Player (player.gd) extends this, so these RPCs
## live on the same player node, and every peer runs it; see CLAUDE.md rule 1.
##
## The owner asks (request_place_teleport / request_lift_teleport); the server
## checks the sender, the stun, the reach and TeleportWorld.can_place, numbers the
## placement, and tells every peer (place_teleport / lift_teleport). Pieces in
## stock are told only to their owner (set_teleport_stock). They are kept
## through deaths, for the whole match. Going through a link needs no RPC: the
## owning peer moves its own player (TeleportStep).

## Server and owning peer: bought pieces not on the board now.
var teleport_stock: Array[TeleportPiece] = []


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
	var piece := TeleportRules.pick(teleport_stock, kind, cell)
	if piece == null or not world.can_place(cell, str(name).to_int(), BuildWorld.of(get_tree())):
		return
	teleport_stock.erase(piece)
	TeleportRules.put_down(piece, cell, world.next_stamp(), world.all())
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
		items.set_teleport_counts(_stock_counts())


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
