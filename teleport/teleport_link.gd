class_name TeleportLink
extends RefCounted

## A connection between two teleport pieces of one team (TeleportRules finds
## them). Plain data, derived from the pieces, never stored or sent.

var a: TeleportPiece
var b: TeleportPiece
## When it was made: the newer end's placement, slides aside (see TeleportPiece).
var freshness := 0
## The newer end's placement, slides included. Settles equal freshness.
var placed := 0


static func between(p_a: TeleportPiece, p_b: TeleportPiece) -> TeleportLink:
	var link := TeleportLink.new()
	link.a = p_a
	link.b = p_b
	link.freshness = maxi(_age(p_a, p_b), _age(p_b, p_a))
	link.placed = maxi(p_a.stamp, p_b.stamp)
	return link


func team() -> int:
	return a.team()


## The end that isn't `piece`, or null when it is on neither.
func other_end(piece: TeleportPiece) -> TeleportPiece:
	if a.id == piece.id:
		return b
	return a if b.id == piece.id else null


## The same link before and after a change has the same key.
func key() -> String:
	return "%d-%d" % [mini(a.id, b.id), maxi(a.id, b.id)]


static func _age(piece: TeleportPiece, partner: TeleportPiece) -> int:
	return piece.slide_stamp if piece.slide_partner == partner.id else piece.stamp
