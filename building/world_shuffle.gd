class_name WorldShuffle
extends RefCounted

## Training only: picks a random change to the arena, so the AI can't learn
## one fixed map. One piece goes (never a spawn floor or a piece a player
## stands on) and one floor or ramp appears where the normal connection rules
## allow (PlacementRules). Pure maths on a registry, no networking: the server
## applies the result through PlayerBuildNet.world_shuffle.

## Attempts at finding a free, connected spot before giving up on adding.
const ADD_TRIES := 40
const RAMP_CHANCE := 0.3


## { "remove": Vector3 or null, "add": Vector3 or null, "type": String }.
## `players`: every player's position (their cells are left alone).
static func pick(registry: Dictionary, players: Array[Vector3], rng: RandomNumberGenerator) -> Dictionary:
	var blocked := _player_cells(players)
	var removable: Array[Vector3] = []
	for cell: Vector3 in registry:
		if not SeedLayout.is_spawn_cell(cell) and not blocked.has(cell):
			removable.append(cell)
	var out := {"remove": null, "add": null, "type": ""}
	var after := registry.duplicate()
	if not removable.is_empty():
		var gone: Vector3 = removable[rng.randi_range(0, removable.size() - 1)]
		out["remove"] = gone
		after.erase(gone)
	var cells: Array = after.keys()
	if cells.is_empty():
		return out
	for i in ADD_TRIES:
		var kind := PlacementRules.RAMP if rng.randf() < RAMP_CHANCE else PlacementRules.FLOOR
		var dir: Vector3 = PlacementRules.AXES[rng.randi_range(0, PlacementRules.AXES.size() - 1)]
		var near: Vector3 = cells[rng.randi_range(0, cells.size() - 1)]
		var spots := PlacementRules.candidates(kind, dir, {near: after[near]}, near, 0.5)
		if spots.is_empty():
			continue
		var spot: Vector3 = spots[rng.randi_range(0, spots.size() - 1)].round()
		if spot == out["remove"] or _touches_player(kind, spot, players):
			continue
		if PlacementRules.is_allowed(kind, spot, dir, after):
			out["add"] = spot
			out["type"] = PlacementRules.FLOOR if kind == PlacementRules.FLOOR else BuildWorld.ramp_type(dir)
			return out
	return out


# The piece under each player and the one their body is in.
static func _player_cells(players: Array[Vector3]) -> Dictionary:
	var out: Dictionary = {}
	for pos: Vector3 in players:
		out[BuildWorld.cell_of(pos)] = true
		out[BuildWorld.cell_of(pos + Vector3.DOWN * 0.5)] = true
	return out


static func _touches_player(kind: String, spot: Vector3, players: Array[Vector3]) -> bool:
	var box := PlacementRules.cell_box(kind, spot).grow(0.3)
	for pos: Vector3 in players:
		if box.has_point(pos) or box.has_point(pos + Vector3.UP):
			return true
	return false
