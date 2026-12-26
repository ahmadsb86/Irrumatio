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
const DATA_SIZE := 7

var id := 0
var kind := CROSS
## Peer id of the player who bought it. Its team follows from that.
var builder := 0
## The floor it stands on. In stock: the one it was last on, or NOWHERE.
var cell := NOWHERE
## When it was last placed: counts placements, so higher is newer. 0 = never.
var stamp := 0
## Moved along the line of this other piece (its id, 0 = none): towards that one
## the move doesn't count as new, and it stays as old as `slide_stamp`.
var slide_partner := 0
var slide_stamp := 0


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
	return [id, kind, builder, cell, stamp, slide_partner, slide_stamp]


static func from_data(data: Array) -> TeleportPiece:
	var piece := TeleportPiece.new()
	if data.size() != DATA_SIZE:
		return piece
	piece.id = data[0]
	piece.kind = data[1]
	piece.builder = data[2]
	piece.cell = data[3]
	piece.stamp = data[4]
	piece.slide_partner = data[5]
	piece.slide_stamp = data[6]
	return piece
