class_name MintNetwork
extends RefCounted

## Which team holds each mint: the one whose own builds connect it to one of that
## team's flag floors (its spawn floor is one). Pieces connect the way they are built onto each other
## (PlacementRules' connections). The first team to connect a mint keeps it
## until its path is cut. Pure maths on the registry, no networking: the server
## runs it whenever the pieces change (PlayerMatchNet) and shares the result.

## It remembers what it was last asked, because a board has hundreds of pieces and each
## change is one of them: a piece added carries on from what was connected, and a loose
## end that breaks takes only itself away. Anything else is worked out anew.

## Where a floor can join a neighbour: step to its cell -> the types that join
## there. Made once, because this runs for every piece on every change.
static var _around_floor: Dictionary[Vector3, Array] = {}

## Last time's question: the pieces, who built them, who held the mints.
static var _pieces: Dictionary = {}
static var _builders: Dictionary = {}
static var _held: Dictionary = {}
## And what came of it: by team, the cells it reached.
static var _reached: Array[Dictionary] = []
## Cell -> the cells joined to it. Only for _pieces.
static var _joined: Dictionary[Vector3, Array] = {}


## The new holder of every mint, given the present ones (cell -> team or NO_TEAM).
static func settle(registry: Dictionary, owners: Dictionary, held: Dictionary) -> Dictionary:
	var changed := _catch_up(registry, owners)
	var anew := _reached.is_empty() or held != _held or changed.size() > 1
	_held = held.duplicate()
	if _reached.is_empty():
		_reached.resize(MatchRules.TEAMS)
	for team in MatchRules.TEAMS:
		if anew or (not changed.is_empty() and not _carry_on(changed[0], team)):
			_reached[team] = reach(registry, owners, held, team)
	var out: Dictionary = {}
	for cell: Vector3 in held:
		var holder: int = held[cell]
		if holder == MatchRules.NO_TEAM or not _reached[holder].has(cell):
			holder = MatchRules.NO_TEAM
			for team in MatchRules.TEAMS:
				if holder == MatchRules.NO_TEAM and _reached[team].has(cell):
					holder = team
		out[cell] = holder
	return out


## By team, every cell its builds connected to its flag floors last time.
static func reached() -> Array[Dictionary]:
	return _reached.duplicate(true)


## Forgets the last question; the next one is worked out anew.
static func forget() -> void:
	_pieces = {}
	_builders = {}
	_held = {}
	_reached = []
	_joined = {}


# Notes what changed since last time. Returns the changed cells.
static func _catch_up(registry: Dictionary, owners: Dictionary) -> Array[Vector3]:
	var changed: Array[Vector3] = []
	for cell: Vector3 in registry:
		if _pieces.get(cell) != registry[cell] or _builders.get(cell) != owners.get(cell):
			changed.append(cell)
	if _pieces.size() + changed.size() != registry.size():  # else all of them are new
		for cell: Vector3 in _pieces:
			if not registry.has(cell):
				changed.append(cell)
	for cell in changed:
		if _pieces.has(cell) and registry.has(cell):
			_reached = []  # another piece in its place
		if registry.has(cell):
			_pieces[cell] = registry[cell]
		else:
			_pieces.erase(cell)
		if owners.has(cell):
			_builders[cell] = owners[cell]
		else:
			_builders.erase(cell)
		for x in range(-1, 2):
			for y in range(-1, 2):
				for z in range(-1, 2):
					_joined.erase(cell + Vector3(x, y, z))
	return changed


# Brings what `team` reached in line with one piece that came or went. Returns false when
# that takes more than a look around it.
static func _carry_on(cell: Vector3, team: int) -> bool:
	var seen := _reached[team]
	if _held.has(cell) or SeedLayout.flag_cells(team).has(cell):
		return false
	if _pieces.has(cell):
		if not _is_ours(cell, _builders, _held, team):
			return true
		for next: Vector3 in _links(cell, _pieces):
			if seen.has(next) and _leads_on(next, _held, team):
				seen[cell] = true
				_flood(cell, _pieces, _builders, _held, team, seen)
				break
		return true
	if not seen.has(cell):
		return true
	var ways := 0
	for x in range(-1, 2):
		for y in range(-1, 2):
			for z in range(-1, 2):
				var near := cell + Vector3(x, y, z)
				if seen.has(near) and near != cell:
					ways += 1
	if ways > 1:
		return false  # something may have been reached through it
	seen.erase(cell)
	return true


## Every cell connected to `team`'s flag floors through its own builds. A mint
## can be passed through too, unless the other team holds it. Only for the pieces settle()
## was last asked about.
static func reach(registry: Dictionary, owners: Dictionary, held: Dictionary, team: int) -> Dictionary:
	var seen: Dictionary = {}
	for start in SeedLayout.flag_cells(team):
		if registry.has(start) and not seen.has(start):
			seen[start] = true
			_flood(start, registry, owners, held, team, seen)
	return seen


# Adds everything reached from `from` on to `seen`.
static func _flood(
	from: Vector3, registry: Dictionary, owners: Dictionary, held: Dictionary, team: int, seen: Dictionary
) -> void:
	var open: Array[Vector3] = [from]
	while not open.is_empty():
		for next: Vector3 in _links(open.pop_back() as Vector3, registry):
			if seen.has(next) or not _is_ours(next, owners, held, team):
				continue
			seen[next] = true
			if _leads_on(next, held, team):
				open.append(next)


# The other team's mint counts as reached (it falls to us once
# their path is cut) but doesn't lead anywhere.
static func _leads_on(cell: Vector3, held: Dictionary, team: int) -> bool:
	return held.get(cell, team) != MatchRules.other_team(team)


static func _links(cell: Vector3, registry: Dictionary) -> Array:
	if not _joined.has(cell):
		_joined[cell] = linked(cell, registry)
	return _joined[cell]


static func _is_ours(cell: Vector3, owners: Dictionary, held: Dictionary, team: int) -> bool:
	if held.has(cell):
		return true
	return owners.has(cell) and SeedLayout.team_of(owners[cell]) == team


## The pieces joined to the one in `cell`.
static func linked(cell: Vector3, registry: Dictionary) -> Array[Vector3]:
	var out: Array[Vector3] = []
	var kind := String(registry[cell])
	if kind.begins_with(PlacementRules.RAMP):
		var up := PlacementRules.parse_dir(kind.get_slice(":", 1))
		for at: Vector3 in [cell + up, cell - up + Vector3.DOWN, cell + Vector3.DOWN]:
			if registry.get(at) == PlacementRules.FLOOR:
				out.append(at)
		for at: Vector3 in [cell + up + Vector3.UP, cell - up + Vector3.DOWN]:
			if registry.get(at) == kind:  # a ramp carrying on the same way
				out.append(at)
		return out
	if _around_floor.is_empty():
		_list_around_floor()
	for step: Vector3 in _around_floor:
		var there: Variant = registry.get(cell + step)
		if there != null and there in _around_floor[step]:
			out.append(cell + step)
	if String(registry.get(cell + Vector3.UP, "")).begins_with(PlacementRules.RAMP):
		out.append(cell + Vector3.UP)  # standing on this floor
	return out


static func _list_around_floor() -> void:
	for axis: Vector3 in PlacementRules.AXES:
		# Another floor, or a ramp whose high end meets this one.
		_around_floor[axis] = [PlacementRules.FLOOR, BuildWorld.ramp_type(-axis)]
		_around_floor[axis + Vector3.UP] = [BuildWorld.ramp_type(axis)]  # rising from its edge
