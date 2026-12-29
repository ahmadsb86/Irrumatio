class_name TeleportLink
extends RefCounted

## A connection between two teleport pieces of one team (TeleportRules finds
## them). Plain data, derived from the pieces, never stored or sent.

var a: TeleportPiece
var b: TeleportPiece


static func between(p_a: TeleportPiece, p_b: TeleportPiece) -> TeleportLink:
	var link := TeleportLink.new()
	link.a = p_a
	link.b = p_b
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
