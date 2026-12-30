class_name WallTests
extends RefCounted

## The arena's walls: where they stand (WallLayout), how they stop a body (GridBody) and
## running along them (WallRun). Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_walls_are_few_and_fair",
	"test_a_streak_is_one_solid_block",
	"test_builds_slip_past_the_walls",
	"test_a_wall_stops_the_body_from_every_side",
	"test_holding_w_runs_along_the_wall",
	"test_running_between_a_floor_below_and_one_above",
	"test_without_keys_the_player_slips_down",
	"test_jumping_off_springs_away",
	"test_the_view_leans_at_once",
	"test_swings_and_builds_stop_at_a_wall",
]

## The outer streak on the host's half: x 7.65 to 10.35, its inner face at z 7.4.
const FACE := 7.4
const BESIDE := FACE - GridBody.HALF_WIDTH - 0.02

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# The player in the air beside the outer wall, facing along it (+X), moving at `velocity`.
func _at_wall(velocity: Vector3, keys: Array[Key]) -> PlayerMovement:
	var movement := t.player.movement
	movement.keys.scripted = true
	for key in keys:
		movement.keys.held_keys[key] = true
	BuildWorld.of(t).apply_snapshot({})
	t.player.rotation.y = -PI / 2.0
	t.player.global_position = Vector3(8.0, -0.3, BESIDE)
	t.player.velocity = velocity
	movement.grid.on_floor = false
	await t._physics_frames(3)
	return movement


func test_walls_are_few_and_fair() -> bool:
	var streaks := WallLayout.streaks()
	t.check(streaks.size() in [4, 5], "4 or 5 streaks (%d)" % streaks.size())
	var heights := {}
	for box in streaks:
		var length := roundi(box.size.dot(WallLayout.along(box)))
		t.check(length in [2, 3], "2 or 3 walls in a row (%d)" % length)
		var same := func(other: AABB) -> bool: return other.is_equal_approx(WallLayout.turned(box))
		t.check(streaks.any(same), "the other team has the same one")
		heights[box.position.y] = true
		for cell: Vector3 in SeedLayout.pieces():
			var tile := AABB(cell - Vector3(0.5, 0.1, 0.5), Vector3(1, 1.5, 1))
			t.check(not tile.intersects(box), "clear of the spawns and mints")
	t.check(heights.size() >= 3, "at different heights")
	return true


func test_a_streak_is_one_solid_block() -> bool:
	var view := WallView.new()
	var streaks := WallLayout.streaks()
	t.check(view.get_child_count() == streaks.size(), "one body for each streak")
	for i in streaks.size():
		var box := streaks[i]
		var body := view.get_child(i) as Node3D
		var looks := body.find_children("*", "MeshInstance3D", true, false)
		t.check(looks.size() == 1, "drawn as one block (%d)" % looks.size())
		var mesh := (looks[0] as MeshInstance3D).mesh
		var seen := mesh.get_aabb()
		seen.position += body.position
		t.check(seen.is_equal_approx(box), "exactly as big as what stops the player")
		# Every face looks outward, and together they leave no hole.
		var points := mesh.get_faces()
		var volume := 0.0
		for j in range(0, points.size(), 3):
			volume -= points[j].dot(points[j + 1].cross(points[j + 2])) / 6.0
		t.check(absf(volume - box.get_volume()) < 0.001, "closed all round (%.3f)" % volume)
		var way := WallLayout.along(box)
		for edge in WallLayout.cell_edges(box.size.dot(way)):
			var at := box.get_center().dot(way) + edge
			t.check(absf(fposmod(at, 1.0) - 0.5) < 0.001, "lines where two cells meet (%.2f)" % at)
	view.free()
	return true


func test_builds_slip_past_the_walls() -> bool:
	for box in WallLayout.streaks():
		var way := WallLayout.along(box)
		var across := way.cross(Vector3.UP).abs()
		var cells := roundi(box.size.dot(way))
		t.check(absf(box.size.dot(way) - (cells - 0.3)) < 0.001, "0.3 shorter than its cells")
		t.check(absf(box.size.y - 0.7) < 0.001, "0.7 tall")
		var plane := box.get_center().dot(across)
		t.check(absf(fposmod(plane, 1.0) - 0.5) < 0.001, "its middle is where two cells meet (%.2f)" % plane)
		# Touching is fine, so look a hair inside.
		var inside := box.grow(-0.001)
		var middle := box.get_center().round()
		for x in range(-3, 4):
			for y in range(-2, 3):
				for z in range(-3, 4):
					var cell := middle + Vector3(x, y, z)
					var slab := AABB(cell - Vector3(0.5, GridBody.SLAB, 0.5), Vector3(1, GridBody.SLAB, 1))
					t.check(not slab.intersects(inside), "a floor at %s clears the wall" % cell)
	return true


func test_a_wall_stops_the_body_from_every_side() -> bool:
	var box := AABB(Vector3(-1, 0, -0.1), Vector3(2, 1.5, 0.2))
	var middle := box.get_center()
	for way: Vector3 in [Vector3.RIGHT, Vector3.LEFT, Vector3.BACK, Vector3.FORWARD, Vector3.UP, Vector3.DOWN]:
		var grid := GridBody.new()
		grid.walls = [box]
		grid.pos = middle - way * 2.5
		for i in 200:
			grid.vel = way * 5.0
			grid.step({}, 1.0 / 165.0)
		t.check((grid.pos - middle).dot(way) < 0.0, "stopped going %s (%s)" % [way, grid.pos])
	return true


func test_holding_w_runs_along_the_wall() -> bool:
	var movement := await _at_wall(Vector3(1, -2, 0.5), [KEY_W])
	t.check(movement.wall.active, "touching it in the air latches on")
	var from := t.player.global_position
	await t._physics_frames(82)
	var ran := t.player.global_position - from
	t.check(absf(ran.x - WallRun.RUN_SPEED * 0.5) < 0.1, "runs along it (%.2f m in half a second)" % ran.x)
	t.check(absf(ran.y) < 0.01, "without falling (%.3f)" % ran.y)
	await t._physics_frames(60)
	t.check(not movement.wall.active and t.player.velocity.y < 0.0, "and falls once past its end")
	return true


func test_running_between_a_floor_below_and_one_above() -> bool:
	var movement := await _at_wall(Vector3(3, 0, 0), [KEY_W])
	t.player.global_position.y = -0.5  # head under the upper floor
	var floors := {}
	for x in range(7, 12):
		floors[Vector3(x, -1, 7)] = PlacementRules.FLOOR
		floors[Vector3(x, 0, 7)] = PlacementRules.FLOOR
	BuildWorld.of(t).apply_snapshot(floors)
	var from := t.player.global_position
	await t._physics_frames(82)
	t.check(movement.wall.active, "still on the wall")
	t.check(t.player.global_position.x - from.x > WallRun.RUN_SPEED * 0.45, "and running along it")
	BuildWorld.of(t).apply_snapshot({})
	return true


func test_without_keys_the_player_slips_down() -> bool:
	var movement := await _at_wall(Vector3(2, -3, 0), [])
	var from := t.player.global_position
	await t._physics_frames(82)
	var slid := t.player.global_position - from
	t.check(absf(slid.y + WallRun.SLIP_SPEED * 0.5) < 0.05, "slips down slowly (%.2f)" % slid.y)
	t.check(absf(slid.x) < 0.01, "straight down (%.3f)" % slid.x)
	await t._physics_frames(165)
	t.check(not movement.wall.active and t.player.velocity.y < -2.0, "and off its foot")
	return true


func test_jumping_off_springs_away() -> bool:
	var movement := await _at_wall(Vector3(3, 0, 0), [KEY_W])
	movement.keys.held_actions[&"ui_accept"] = true
	await t._physics_frames(2)
	t.check(not movement.wall.active and t.player.velocity.y > 3.0, "up and off")
	await t._physics_frames(30)
	t.check(t.player.global_position.z < BESIDE - 0.3, "away from the wall (%.2f)" % t.player.global_position.z)
	t.player.global_position = Vector3(9.0, -0.3, BESIDE)
	await t._physics_frames(3)
	t.check(not movement.wall.active, "the same wall doesn't hold twice in one jump")
	movement.grid.on_floor = true
	await t._physics_frames(2)
	t.player.global_position = Vector3(9.0, -0.3, BESIDE)
	t.player.velocity = Vector3.ZERO
	await t._physics_frames(3)
	t.check(movement.wall.active, "after landing it does")
	return true


func test_the_view_leans_at_once() -> bool:
	await _at_wall(Vector3(3, 0, 0), [KEY_W])
	var moves := CameraMoves.new()
	for i in 6:
		moves.tick(0.01, false, 1.0)
	t.check(moves.tilt > CameraMoves.WALL_LEAN * 0.85, "nearly all the way in 0.06 s")
	var view := t.player.player_hud.camera_feel.camera
	for i in 30:
		view.follow(0.01)
	t.check(view.moves.tilt > deg_to_rad(10.0), "a wall on the right leans the head left (%.2f)" % view.moves.tilt)
	t.player.global_position.z -= 1.0
	await t._physics_frames(2)
	for i in 30:
		view.follow(0.01)
	t.check(absf(view.moves.tilt) < 0.01, "and it is level again off the wall")
	return true


func test_swings_and_builds_stop_at_a_wall() -> bool:
	await t._physics_frames(1)
	var space := t.player.get_world_3d().direct_space_state
	var from := Vector3(9.0, -0.5, 6.5)
	var ray := PhysicsRayQueryParameters3D.create(from, from + Vector3.BACK * 2.0, MeleeHitArea.BREAK_MASK)
	var hit := space.intersect_ray(ray)
	t.check(not hit.is_empty() and absf((hit.position as Vector3).z - FACE) < 0.01, "a wall is in the way")
	t.check(BuildWorld.piece_cell(hit.get("collider") as Node) == null, "but it is no piece, so it can't be broken")
	return true
