class_name TeleportPiece
extends RefCounted

## One teleport piece: placed on a floor, or in its owner's stock. Plain data,
## the same on every peer. to_data / from_data are how the RPCs carry it.

const CROSS := "cross"
const ORTHO := "ortho"
const ZONE := "zone"
const KINDS: Array[String] = [CROSS, ORTHO, ZONE]
## The cell of a piece that has never been placed.
const NOWHERE := Vector3.INF
const DATA_SIZE := 4

var id := 0
var kind := CROSS
## Peer id of the player it belongs to: who bought it, or captured it last. Its team follows from that.
var builder := 0
## The floor it stands on. In stock: the one it was last on, or NOWHERE.
var cell := NOWHERE


static func make(p_id: int, p_kind: String, p_builder: int) -> TeleportPiece:
	var piece := TeleportPiece.new()
	piece.id = p_id
	piece.kind = p_kind
	piece.builder = p_builder
	return piece


func team() -> int:
	return SeedLayout.team_of(builder)


func copy() -> TeleportPiece:
	return from_data(to_data())


func to_data() -> Array:
	return [id, kind, builder, cell]


static func from_data(data: Array) -> TeleportPiece:
	var piece := TeleportPiece.new()
	if data.size() != DATA_SIZE:
		return piece
	piece.id = data[0]
	piece.kind = data[1]
	piece.builder = data[2]
	piece.cell = data[3]
	return piece
