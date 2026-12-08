class_name PlacementRulesTests
extends RefCounted

## PlacementRules / AimGeometry on hand-made registries (no scene needed).
## Run by tests/test_runner.gd. The ray starts at eye height (y = -0.5) above
## the floor at y = -1, like a standing player.

const TESTS: Array[String] = [
	"test_rules_floor_extends_floor",
	"test_rules_nothing_without_support",
	"test_rules_ramp_faces_player",
	"test_rules_ramp_chain_needs_same_facing",
	"test_rules_closest_spot_wins",
	"test_rules_skip_own_cell",
	"test_rules_build_on_crosshair",
	"test_rules_no_floor_hidden_behind_ramp",
	"test_rules_no_ramp_behind_you",
]

const NORTH := Vector3(0, 0, -1)
const EAST := Vector3(1, 0, 0)
const EYE := Vector3(0, -0.5, 0)
const REACH := 1.8

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_rules_floor_extends_floor() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	var p := PlacementRules.find_placement("floor", EYE, NORTH, REACH, NORTH, reg)
	t.check_eq(p.get("pos"), Vector3(0, -1, -1), "floor continues the floor ahead")
	return true


func test_rules_nothing_without_support() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	# Looking up: the ray only passes cells nothing could attach to.
	var up := Vector3(0, 0.8, -0.6).normalized()
	t.check(PlacementRules.find_placement("floor", EYE, up, REACH, NORTH, reg).is_empty(), "no floor in the air")
	t.check(PlacementRules.find_placement("ramp", EYE, up, REACH, NORTH, reg).is_empty(), "no ramp in the air")
	t.check(PlacementRules.find_placement("floor", EYE, NORTH, REACH, NORTH, {}).is_empty(), "nothing to attach to")
	return true


func test_rules_ramp_faces_player() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	for facing: Vector3 in [NORTH, EAST]:
		var p := PlacementRules.find_placement("ramp", EYE, facing, REACH, facing, reg)
		t.check_eq(p.get("pos"), Vector3(0, 0, 0) + facing, "ramp starts at the floor edge (%s)" % facing)
		t.check_eq(p.get("dir"), facing, "ramp rises the way the player faces (%s)" % facing)
	return true


func test_rules_ramp_chain_needs_same_facing() -> bool:
	var reg := {Vector3(0, 0, -1): "ramp:0,0,-1"}
	var eye := Vector3(0, 0.5, -1)  # standing on the ramp's high end
	var p := PlacementRules.find_placement("ramp", eye, NORTH, REACH, NORTH, reg)
	t.check_eq(p.get("pos"), Vector3(0, 1, -2), "ramp continues upward when facing the same way")
	t.check(PlacementRules.find_placement("ramp", eye, EAST, REACH, EAST, reg).is_empty(), "no sideways ramp chain")
	return true


func test_rules_closest_spot_wins() -> bool:
	var reg := {Vector3(0, -1, 0): "floor", Vector3(0, -1, -1): "floor"}
	var p := PlacementRules.find_placement("floor", EYE, NORTH, REACH, NORTH, reg)
	t.check_eq(p.get("pos"), Vector3(0, -1, -2), "first free spot along the ray")
	t.check(p.get("inferred"), "looking straight ahead, the floor below is inferred")
	t.check_eq(PlacementRules.find_placement("floor", EYE, NORTH, 0.9, NORTH, reg), {}, "nothing within reach")
	var down := (Vector3(0, -1, -2) - EYE).normalized()  # crosshair on that tile
	t.check(not PlacementRules.find_placement("floor", EYE, down, 3.0, NORTH, reg).get("inferred"), "crosshair hit")
	# The tile's nearest edge is ~1.58 m from the eye: out of a 1.5 m reach for
	# inferred builds too, though it is within SNAP_DISTANCE of the ray's end.
	t.check_eq(PlacementRules.find_placement("floor", EYE, NORTH, 1.5, NORTH, reg), {}, "inferred has the same reach")
	return true


func test_rules_skip_own_cell() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	var down := Vector3(0, -1, -0.05).normalized()
	var p := PlacementRules.find_placement("ramp", EYE, down, REACH, NORTH, reg)
	t.check(p.get("pos") != Vector3(0, 0, 0), "no ramp in the player's own cell")
	return true


# Wherever the crosshair lands on the floor plane inside a free, connected
# tile, that tile is built: no invisible 1x1x1 wall in front of it.
func test_rules_build_on_crosshair() -> bool:
	var reg := {Vector3(0, -1, 0): "floor", Vector3(1, -1, 0): "floor", Vector3(0, -1, -1): "floor"}
	var misses := 0
	for yaw_step in 24:
		for pitch_step in range(3, 12):
			var yaw := TAU * yaw_step / 24.0
			var pitch := -deg_to_rad(pitch_step * 6.0)
			var dir := Vector3(-sin(yaw) * cos(pitch), sin(pitch), -cos(yaw) * cos(pitch))
			var hit := (-1.0 - EYE.y) / dir.y  # where the crosshair meets the floor plane
			if hit > REACH:
				continue
			var cell := (EYE + dir * hit).round()
			cell.y = -1
			var valid := not reg.has(cell) and PlacementRules.is_allowed("floor", cell, Vector3.ZERO, reg)
			if not valid:
				continue
			var p := PlacementRules.find_placement("floor", EYE, dir, REACH, NORTH, reg)
			if p.get("pos") != cell:
				misses += 1
				push_error("crosshair on %s, chose %s (yaw %d, pitch %d)" % [cell, p.get("pos"), yaw_step, pitch_step])
	t.check_eq(misses, 0, "floor goes where the crosshair lands")
	var diag := (Vector3(1, -1, -1) - EYE).normalized()
	var diag_pos: Variant = PlacementRules.find_placement("floor", EYE, diag, REACH, NORTH, reg).get("pos")
	t.check_eq(diag_pos, Vector3(1, -1, -1), "diagonal tile under the crosshair")
	return true


# Walked from a floor onto a fresh ramp, facing up it: the connection rules
# allow a ramp on the floor just left (behind you, the sandwich), but the
# separate behind check refuses it, while the next ramp up ahead is still fine.
func test_rules_no_ramp_behind_you() -> bool:
	var reg := {Vector3(0, -1, 0): "floor", Vector3(0, 0, -1): "ramp:0,0,-1"}
	var feet := Vector3(0, -0.4, -1.1)  # halfway up the ramp
	var behind := Vector3(0, 0, 0)  # a ramp standing on the floor just left
	t.check(PlacementRules.candidates("ramp", NORTH, reg, feet, 3.0).has(behind), "rules offer the ramp behind")
	t.check(PlacementRules.ramp_behind(behind, feet, NORTH), "a ramp behind you is refused")
	t.check(not PlacementRules.ramp_behind(Vector3(0, 1, -2), feet, NORTH), "the next ramp up ahead is allowed")
	t.check(
		not PlacementRules.ramp_behind(Vector3(0, 0, -1), Vector3(0, -0.6, 0), NORTH), "a ramp just ahead is allowed"
	)
	t.check(PlacementRules.ramp_behind(Vector3(1, 0, 0), Vector3(0, -0.6, 0), EAST * -1.0), "behind works on X too")
	return true


# Standing on a floor with a ramp just ahead, rising away (as in the seed arena).
# The tile under the ramp, at its lower level, is hidden behind the slope you
# are looking at, so it must not be offered.
func test_rules_no_floor_hidden_behind_ramp() -> bool:
	var reg := {Vector3(0, -1, 0): "floor", Vector3(0, 0, -1): "ramp:0,0,-1"}
	var ramp := AimGeometry.surface("ramp", Vector3(0, 0, -1), NORTH)
	var hidden := Vector3(0, -1, -1)
	var offered := 0
	var looked_at_ramp := 0
	for i in 12:
		var dir := (Vector3(0, -0.95 + i * 0.08, -1.0) - EYE).normalized()
		var ramp_t := AimGeometry.ray_hits_quad(ramp, EYE, dir, REACH)
		if ramp_t == INF:
			continue
		looked_at_ramp += 1
		# The build ray stops at the ramp, as the physics ray does in game.
		if PlacementRules.find_placement("floor", EYE, dir, ramp_t, NORTH, reg).get("pos") == hidden:
			offered += 1
	t.check(looked_at_ramp > 3, "the sweep looks at the ramp")
	t.check_eq(offered, 0, "floor hidden under the ramp is never offered")
	t.check(PlacementRules.is_allowed("floor", hidden, Vector3.ZERO, reg), "the hidden tile is otherwise a legal spot")
	return true
