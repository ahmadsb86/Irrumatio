class_name TeleportRules
extends RefCounted

## Which teleport pieces connect: a cross reaches along both diagonals, an ortho
## along its row and column, a zone the 8 cells around it; two pieces of a team
## connect when one reaches the other. Nothing standing in between, and no
## link of the other team, gets in the way.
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


## Every connection between these pieces.
static func links(pieces: Array[TeleportPiece]) -> Array[TeleportLink]:
	var out: Array[TeleportLink] = []
	for i in pieces.size():
		for j in range(i + 1, pieces.size()):
			var a := pieces[i]
			var b := pieces[j]
			if a.team() == b.team() and (reaches(a, flat(b.cell)) or reaches(b, flat(a.cell))):
				out.append(TeleportLink.between(a, b))
	return out


## Of the links ending at `piece`, the other end most in line with `look` (flat
## direction), or null when it is connected to nothing. The nearest of those
## straight behind one another, so a row of pieces is walked one by one.
static func destination(piece: TeleportPiece, live: Array[TeleportLink], look: Vector2) -> TeleportPiece:
	var best: TeleportPiece = null
	var best_match := -INF
	for link in live:
		var end := link.other_end(piece)
		if end == null:
			continue
		var in_line := look.normalized().dot((flat(end.cell) - flat(piece.cell)).normalized())
		var same_way := best != null and is_equal_approx(in_line, best_match)
		if same_way and _gap(piece, end) >= _gap(piece, best):
			continue
		if same_way or in_line > best_match:
			best_match = in_line
			best = end
	return best


static func _gap(a: TeleportPiece, b: TeleportPiece) -> float:
	return flat(a.cell).distance_to(flat(b.cell))


## Of the unplaced pieces in `stock`, one of this kind, or null.
static func pick(stock: Array[TeleportPiece], kind: String) -> TeleportPiece:
	for piece in stock:
		if piece.kind == kind:
			return piece
	return null
