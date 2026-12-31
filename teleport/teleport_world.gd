class_name TeleportWorld
extends Node

## The placed teleport pieces on this machine and the links between them. One
## per machine at /root/TeleportWorld, on every peer; it never sends or receives
## RPCs. PlayerTeleportNet's broadcasts change it; TeleportView draws it, and
## TeleportStep moves the local player by it.

signal changed
## A player went through this link (every peer notices it for itself, for show).
signal hopped(link: TeleportLink)
## Someone is capturing the piece on this cell: again and again while it goes on.
signal contested(cell: Vector3)

const NODE_NAME := "TeleportWorld"
## Metres a synced position may lag behind the tile's edge and still count as
## arriving on it (link_near).
const HOP_SLACK := 0.4
## The same for the tile it came from, which a swing reaches from further off.
const SWING_SLACK := MeleeHitArea.BREAK_RANGE + HOP_SLACK

## Floor cell -> the piece on it.
var pieces: Dictionary[Vector3, TeleportPiece] = {}
var live: Array[TeleportLink] = []
## Server: numbers pieces, never reused.
var _last_id := 0


## This machine's TeleportWorld, created on first use.
static func of(tree: SceneTree) -> TeleportWorld:
	var world := tree.root.get_node_or_null(NODE_NAME) as TeleportWorld
	if world == null or world.is_queued_for_deletion():
		if world:
			world.name = NODE_NAME + "_old"  # free the name for the new one
		world = TeleportWorld.new()
		world.name = NODE_NAME
		tree.root.add_child(world)
	return world


## Server: the number of the next piece sold.
func take_id() -> int:
	_last_id += 1
	return _last_id


func has_piece(cell: Vector3) -> bool:
	return pieces.has(cell)


## The placed pieces, oldest bought first: the same order on every peer.
func all() -> Array[TeleportPiece]:
	var out: Array[TeleportPiece] = pieces.values()
	out.sort_custom(func(x: TeleportPiece, y: TeleportPiece) -> bool: return x.id < y.id)
	return out


func place(piece: TeleportPiece) -> void:
	pieces[piece.cell] = piece
	_relink()


## Takes the piece off `cell` and returns it, or null when there is none.
func lift(cell: Vector3) -> TeleportPiece:
	if not pieces.has(cell):
		return null
	var piece := pieces[cell]
	pieces.erase(cell)
	_relink()
	return piece


## The piece on `cell` belongs to `peer_id` from now on.
func hand_over(cell: Vector3, peer_id: int) -> void:
	if pieces.has(cell):
		pieces[cell].builder = peer_id
		_relink()


## Makes the placed pieces exactly these (a joining client, or a new match).
func set_all(new_pieces: Array[TeleportPiece]) -> void:
	pieces.clear()
	for piece in new_pieces:
		pieces[piece.cell] = piece
	_relink()


## How many pieces of this kind the player has on the board.
func count_of(peer_id: int, kind: String) -> int:
	var count := 0
	for piece in all():
		count += int(piece.builder == peer_id and piece.kind == kind)
	return count


## Where a player of `team` hitting the piece on `cell` and facing `look` goes: the
## connected piece, or null (no piece there, not theirs, or not connected).
func destination(cell: Vector3, team: int, look: Vector2) -> TeleportPiece:
	if not pieces.has(cell) or pieces[cell].team() != team:
		return null
	return TeleportRules.destination(pieces[cell], live, look)


## The live link of `team` that a body jumping from `from` to `to` went through, or null:
## how other peers tell a teleport from a fast run. The one starting nearest, of several.
func link_near(from: Vector3, to: Vector3, team: int) -> TeleportLink:
	var best: TeleportLink = null
	var least := 0.5 + SWING_SLACK
	for link in live:
		if link.team() != team:
			continue
		for start: TeleportPiece in [link.a, link.b]:
			var gap := _gap(from, start)
			if gap <= least and _gap(to, link.other_end(start)) <= 0.5 + HOP_SLACK:
				best = link
				least = gap
	return best


## True when a piece may stand on `cell`: a floor any player built, with no
## teleport on it yet, away from both spawns.
func can_place(cell: Vector3, builds: BuildWorld) -> bool:
	if builds.registry.get(cell) != PlacementRules.FLOOR or SeedLayout.is_fixed_cell(cell):
		return false
	return not TeleportRules.near_spawn(cell) and not pieces.has(cell)


# How far a body is from the middle of a piece's tile, along the axis it is further on.
static func _gap(body: Vector3, piece: TeleportPiece) -> float:
	var off := (TeleportRules.flat(body) - TeleportRules.flat(piece.cell)).abs()
	return maxf(off.x, off.y)


func _relink() -> void:
	live = TeleportRules.links(all())
	changed.emit()
