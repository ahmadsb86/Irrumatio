class_name FootGround
extends RefCounted

## What is under a player's feet, read from the built pieces: whether they stand on
## something, and which footstep it makes. Works the same for this player and for
## others, whose own game doesn't say when they touch the ground. Pure lookups.

const CLAY := "step_clay"
const STONE := "step_stone"
const RAMP := "step_ramp"
const TELEPORT := "step_teleport"
const CRACKED := "step_cracked"
## How far the feet may be over a piece and still stand on it: another player's
## place is a little behind and smoothed.
const REACH := 0.09
## How far they may seem sunk into it.
const SINK := 0.16


static func feet_of(body: Vector3) -> Vector3:
	return body + Vector3.DOWN * GridBody.FEET_BELOW_ORIGIN


## The piece the feet stand on, or null in the air. The highest one counts.
static func cell_under(feet: Vector3, registry: Dictionary) -> Variant:
	var best: Variant = null
	var best_top := -INF
	for x in range(floori(feet.x - GridBody.HALF_WIDTH + 0.5), floori(feet.x + GridBody.HALF_WIDTH + 0.5) + 1):
		for z in range(floori(feet.z - GridBody.HALF_WIDTH + 0.5), floori(feet.z + GridBody.HALF_WIDTH + 0.5) + 1):
			for y in range(floori(feet.y - REACH), ceili(feet.y + 1.0 + SINK) + 1):
				var cell := Vector3(x, y, z)
				if not registry.has(cell):
					continue
				var top := _top(cell, registry[cell] as String, feet)
				if feet.y - top <= REACH and top - feet.y <= SINK and top > best_top:
					best_top = top
					best = cell
	return best


## The footstep a piece makes.
static func step_sound(cell: Vector3, world: BuildWorld, teleports: TeleportWorld) -> String:
	if teleports and teleports.has_piece(cell):
		return TELEPORT
	if SeedLayout.is_fixed_cell(cell):
		return STONE
	if world.is_damaged(cell):
		return CRACKED
	if String(world.registry.get(cell, "")).begins_with(PlacementRules.RAMP):
		return RAMP
	return CLAY


# The height of a piece's surface where the feet are: a ramp's is the highest part of
# it under them, as GridBody has it.
static func _top(cell: Vector3, kind: String, feet: Vector3) -> float:
	if not kind.begins_with(PlacementRules.RAMP):
		return cell.y
	var dir := PlacementRules.parse_dir(kind.get_slice(":", 1))
	var along := (feet - cell).dot(dir) + GridBody.HALF_WIDTH
	return cell.y - 0.5 + clampf(along, -0.5, 0.5)
