class_name TeleportRules
extends RefCounted

## Which teleport pieces connect, taken over exactly from the 2D game
## (abstraction/engine.js; tests/teleport_cases.json holds its answers):
##   - a cross reaches along both diagonals, an ortho along its row and column,
##     a zone the 8 cells around it; two pieces of a team connect when one
##     reaches the other;
##   - any piece, of either team, standing on the line between them blocks it;
##   - where links of opposing teams cross, the newer one cuts the older. A cut
##     link comes back when its cutter goes.
## The board is the arena seen from above, so height makes no difference.
## Pure maths, no scene access and no networking: every peer gets the same links
## from the same pieces.

const ZONE_RADIUS := 1.0


## The board square of a cell: seen from above.
static func flat(cell: Vector3) -> Vector2:
	return Vector2(cell.x, cell.z)


## True when `piece` reaches the square `at` (its own square doesn't count).
static func reaches(piece: TeleportPiece, at: Vector2) -> bool:
	var off := (at - flat(piece.cell)).abs()
	if off == Vector2.ZERO:
		return false
	match piece.kind:
		TeleportPiece.ORTHO:
			return off.x == 0.0 or off.y == 0.0
		TeleportPiece.CROSS:
			return off.x == off.y
	return maxf(off.x, off.y) <= ZONE_RADIUS


## Splits every possible connection into those that work ("live") and those cut
## by the other team ("cut"), both Array[TeleportLink].
static func resolve(pieces: Array[TeleportPiece]) -> Dictionary[String, Array]:
	var live: Array[TeleportLink] = []
	var cut: Array[TeleportLink] = []
	var all := possible_links(pieces)
	all.sort_custom(_is_stronger)
	for link in all:
		var is_cut := false
		for winner in live:
			is_cut = is_cut or (winner.team() != link.team() and _links_cross(winner, link))
		(cut if is_cut else live).append(link)
	return {"live": live, "cut": cut}


## Every connection nothing stands in the way of, crossings aside.
static func possible_links(pieces: Array[TeleportPiece]) -> Array[TeleportLink]:
	var out: Array[TeleportLink] = []
	for i in pieces.size():
		for j in range(i + 1, pieces.size()):
			var a := pieces[i]
			var b := pieces[j]
			if a.team() != b.team() or not (reaches(a, flat(b.cell)) or reaches(b, flat(a.cell))):
				continue
			if not _is_blocked(a, b, pieces):
				out.append(TeleportLink.between(a, b))
	return out


## Of the links ending at `piece`, the other end most in line with `look` (flat
## direction), or null when it is connected to nothing.
static func destination(piece: TeleportPiece, live: Array[TeleportLink], look: Vector2) -> TeleportPiece:
	var best: TeleportPiece = null
	var best_match := -INF
	for link in live:
		var end := link.other_end(piece)
		if end == null:
			continue
		var in_line := look.normalized().dot((flat(end.cell) - flat(piece.cell)).normalized())
		if in_line > best_match:
			best_match = in_line
			best = end
	return best


## Of the unplaced pieces in `stock`, the one of this kind to put on `cell`:
## the one lifted from there if there is one, else the last lifted. Or null.
static func pick(stock: Array[TeleportPiece], kind: String, cell: Vector3) -> TeleportPiece:
	var found: TeleportPiece = null
	for piece in stock:
		if piece.kind != kind:
			continue
		found = piece
		if piece.cell == cell:
			break
	return found


## Puts `piece` on `cell` as placement number `stamp`, among the `others`
## already placed. Putting it back where it was makes nothing new.
static func put_down(piece: TeleportPiece, cell: Vector3, stamp: int, others: Array[TeleportPiece]) -> void:
	if piece.cell == cell:
		return
	var pivot := _slide_pivot(piece, cell, others)
	piece.slide_partner = pivot.id if pivot else 0
	piece.slide_stamp = piece.stamp if pivot else 0
	piece.stamp = stamp
	piece.cell = cell


# A piece moved along the row, column or diagonal of a friendly one slides: its
# connection to that one stays as old as it was. Otherwise wiggling a piece on
# its own line would win every crossing.
static func _slide_pivot(piece: TeleportPiece, to: Vector3, others: Array[TeleportPiece]) -> TeleportPiece:
	if not piece.cell.is_finite():
		return null
	for other in others:
		if other.id == piece.id or other.team() != piece.team():
			continue
		var was := flat(piece.cell) - flat(other.cell)
		var now := flat(to) - flat(other.cell)
		if other.kind == TeleportPiece.ORTHO:
			if (was.x == 0.0 and now.x == 0.0) or (was.y == 0.0 and now.y == 0.0):
				return other
		elif other.kind == TeleportPiece.CROSS:
			if (was.x == was.y and now.x == now.y) or (was.x == -was.y and now.x == -now.y):
				return other
	return null


static func _is_blocked(a: TeleportPiece, b: TeleportPiece, pieces: Array[TeleportPiece]) -> bool:
	for piece in pieces:
		if piece != a and piece != b and _strictly_between(flat(piece.cell), flat(a.cell), flat(b.cell)):
			return true
	return false


static func _strictly_between(p: Vector2, a: Vector2, b: Vector2) -> bool:
	var along := b - a
	var off := p - a
	return off.cross(along) == 0.0 and off.dot(along) > 0.0 and off.dot(along) < along.length_squared()


# Whether the open segments cross. Shared ends and overlaps don't count. Whole
# numbers only, so a crossing exactly at a piece is never misjudged.
static func _links_cross(x: TeleportLink, y: TeleportLink) -> bool:
	var a := flat(x.a.cell)
	var b := flat(x.b.cell)
	var c := flat(y.a.cell)
	var d := flat(y.b.cell)
	return _side(a, b, c) * _side(a, b, d) < 0.0 and _side(c, d, a) * _side(c, d, b) < 0.0


static func _side(from: Vector2, to: Vector2, point: Vector2) -> float:
	return signf((to - from).cross(point - from))


# Sort order: the newest link first.
static func _is_stronger(x: TeleportLink, y: TeleportLink) -> bool:
	if x.freshness != y.freshness:
		return x.freshness > y.freshness
	if x.placed != y.placed:
		return x.placed > y.placed
	return x.key() < y.key()
