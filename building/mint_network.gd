class_name MintNetwork
extends RefCounted

## Which team holds each mint: the one whose own builds connect it to that
## team's spawn floor. Pieces connect the way they are built onto each other
## (PlacementRules' connections). The first team to connect a mint keeps it
## until its path is cut. Pure maths on the registry, no networking: the server
## runs it whenever the pieces change (PlayerMatchNet) and shares the result.

## Where a floor can join a neighbour: step to its cell -> the types that join
## there. Made once, because this runs for every piece on every change.
static var _around_floor: Dictionary[Vector3, Array] = {}


## The new holder of every mint, given the present ones (cell -> team or NO_TEAM).
static func settle(registry: Dictionary, owners: Dictionary, held: Dictionary) -> Dictionary:
	var reached: Array[Dictionary] = []
	for team in MatchRules.TEAMS:
		reached.append(reach(registry, owners, held, team))
	var out: Dictionary = {}
	for cell: Vector3 in held:
		var holder: int = held[cell]
		if holder == MatchRules.NO_TEAM or not reached[holder].has(cell):
			holder = MatchRules.NO_TEAM
			for team in MatchRules.TEAMS:
				if holder == MatchRules.NO_TEAM and reached[team].has(cell):
					holder = team
		out[cell] = holder
	return out


## Every cell connected to `team`'s spawn floor through its own builds. A mint
## can be passed through too, unless the other team holds it.
static func reach(registry: Dictionary, owners: Dictionary, held: Dictionary, team: int) -> Dictionary:
	var start := SeedLayout.team_spawn_cell(team)
	var seen: Dictionary = {}
	if not registry.has(start):
		return seen
	seen[start] = true
	var open: Array[Vector3] = [start]
	while not open.is_empty():
		var cell: Vector3 = open.pop_back()
		for next: Vector3 in linked(cell, registry):
			if seen.has(next) or not _is_ours(next, owners, held, team):
				continue
			seen[next] = true
			# The other team's mint counts as reached (it falls to us once
			# their path is cut) but doesn't lead anywhere.
			if held.get(next, team) != MatchRules.other_team(team):
				open.append(next)
	return seen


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
