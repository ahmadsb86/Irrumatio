class_name TestRunner
extends SceneTree

## Headless test runner. Exit code 0 = all passed, 1 = something failed.
##   Summer.exe --headless --path . --script res://tests/test_runner.gd
## (or run tools/verify.ps1, which also does the compile check and lint.)
##
## Tests spawn a real player.tscn named "1". With no network peer set, Godot
## uses an offline peer whose id is 1, so this player is both the server and
## its own client: server-side checks (reach) and client-side rules
## (placement) can both be exercised without a second instance.
## Each test returns true on its last line so a test that dies on a runtime
## error is still counted as failed.

const PLAYER_SCENE := preload("res://player.tscn")
const TESTS: Array[String] = [
	"test_snap_axis",
	"test_seed_layout_spawns_every_piece",
	"test_spawns_are_at_opposite_ends",
	"test_landing_on_the_opponent_spawn_scores",
	"test_build_quota_and_refund",
	"test_ramp_rotation_round_trip",
	"test_server_rejects_out_of_reach_floor",
	"test_server_accepts_in_reach_floor",
	"test_server_rejects_out_of_reach_deletion",
	"test_ramp_yaw_matches_spawn",
	"test_floor_placement_looking_ahead",
	"test_ramp_placement_looking_down",
	"test_no_building_in_the_air",
	"test_no_building_right_after_landing",
	"test_preview_follows_build_tool",
	"test_holding_build_builds_each_new_cell_once",
]

var passed := 0
var failed := 0
var player: Player


func _initialize() -> void:
	await process_frame  # root joins the tree on the first frame
	var suites: Dictionary = {}  # test name -> object that runs it
	for t: String in TESTS:
		suites[t] = self
	var sync_tests := BuildSyncTests.new(self)
	for t: String in BuildSyncTests.TESTS:
		suites[t] = sync_tests
	var rules_tests := PlacementRulesTests.new(self)
	for t: String in PlacementRulesTests.TESTS:
		suites[t] = rules_tests
	var combat_tests := CombatTests.new(self)
	for t: String in CombatTests.TESTS:
		suites[t] = combat_tests
	var health_tests := HealthTests.new(self)
	for t: String in HealthTests.TESTS:
		suites[t] = health_tests
	var throw_tests := ThrowTests.new(self)
	for t: String in ThrowTests.TESTS:
		suites[t] = throw_tests
	var ai_tests := AiTests.new(self)
	for t: String in AiTests.TESTS:
		suites[t] = ai_tests
	for t: String in suites:
		await _reset_world()
		var target: Object = suites[t]
		var ok: Variant = await target.call(t)
		if ok != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error?)" % t)
	print("Results: %d passed, %d failed" % [passed, failed])
	_clear_world()
	await process_frame
	quit(1 if failed > 0 else 0)


# --- helpers -----------------------------------------------------------------


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error("FAIL " + label)


func check_eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, expected, actual])


func _clear_world() -> void:
	for child: Node in root.get_children():
		child.queue_free()


# Fresh player (named "1") on the fixture arena (TestArena), standing still on floor (0, -1, 0).
func _reset_world() -> void:
	_clear_world()
	await process_frame
	player = PLAYER_SCENE.instantiate() as Player
	player.name = "1"
	root.add_child(player)
	BuildWorld.build_quota = 1000  # the fixture arena is crowded; the quota has its own test
	BuildWorld.of(self).apply_snapshot(TestArena.PIECES)  # the fixture arena most tests aim at
	player.global_position = Vector3(0, -0.6, 0)
	await _physics_frames(60)  # let gravity settle the player onto the floor


func _physics_frames(n: int) -> void:
	for i in n:
		await physics_frame


# Floor / Ramp roots only (a piece scene can have more nodes in the group).
func _count_buildables() -> int:
	var n := 0
	for node: Node in get_nodes_in_group("buildable"):
		if node is Floor or node is Ramp:
			n += 1
	return n


# Build reach (0.9 m) only reaches the next tile from near a tile's edge: stand
# at the front edge of the seed floor (0, -1, -1), so (0, -1, -2) is in reach.
func _stand_at_edge() -> void:
	player.global_position = Vector3(0, -0.6, -1.35)
	await _physics_frames(30)


func _look(pitch: float, yaw: float) -> void:
	player.rotation.y = yaw
	player.camera.rotation.x = pitch
	await _physics_frames(2)
	player.build_ray.force_raycast_update()


# --- tests -------------------------------------------------------------------


func test_snap_axis() -> bool:
	check_eq(BuildController.snap_axis(Vector3(0.9, 5, 0.2)), Vector3(1, 0, 0), "snap +x")
	check_eq(BuildController.snap_axis(Vector3(-0.1, -2, -0.7)), Vector3(0, 0, -1), "snap -z")
	return true


func test_seed_layout_spawns_every_piece() -> bool:
	BuildWorld.of(self).apply_snapshot(SeedLayout.pieces())
	check_eq(player.building_registry.size(), SeedLayout.LINE_LENGTH, "registry is the line")
	check_eq(_count_buildables(), SeedLayout.LINE_LENGTH, "one node per line floor")
	return true


func test_ramp_rotation_round_trip() -> bool:
	for dir: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var pos := Vector3(20, 5, 20) + dir * 2
		player.spawn_ramp(pos, dir)
		var ramp: Ramp = null
		for node: Node in get_nodes_in_group("buildable"):
			if node is Ramp and (node as Ramp).global_position.is_equal_approx(pos):
				ramp = node
		check(ramp != null, "ramp spawned for %s" % dir)
		if ramp:
			check_eq(ramp.get_pointing(), dir, "get_pointing() matches spawn dir %s" % dir)
	return true


func test_server_rejects_out_of_reach_floor() -> bool:
	var before := player.building_registry.size()
	player.request_floor.rpc_id(1, player.global_position + Vector3(20, 0, 0))
	check_eq(player.building_registry.size(), before, "far floor request ignored")
	return true


func test_server_accepts_in_reach_floor() -> bool:
	var target := Vector3(0, -1, 2)  # next to the seed floor (0, -1, 1)
	player.request_floor.rpc_id(1, target)
	check(player.is_buildable_at_location(target), "near floor request builds")
	return true


func test_server_rejects_out_of_reach_deletion() -> bool:
	var far_piece: Node3D = null
	for node: Node in get_nodes_in_group("buildable"):
		if (node as Node3D).global_position.distance_to(player.global_position) > Player.SERVER_REACH + 3.0:
			far_piece = node
			break
	check(far_piece != null, "found a far piece")
	if far_piece:
		player.request_deletion.rpc_id(1, BuildWorld.piece_cell(far_piece))
		await process_frame
		check(is_instance_valid(far_piece) and not far_piece.is_queued_for_deletion(), "far deletion ignored")
	return true


func test_ramp_yaw_matches_spawn() -> bool:
	for dir: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var pos := Vector3(30, 5, 30) + dir * 2
		player.spawn_ramp(pos, dir)
		for node: Node in get_nodes_in_group("buildable"):
			if node is Ramp and (node as Ramp).global_position.is_equal_approx(pos):
				var r := (node as Ramp).rotation.y
				check(is_equal_approx(r, PlacementRules.ramp_yaw(dir)), "preview yaw = spawned yaw for %s" % dir)
	return true


# In game: standing on seed floor (0, -1, 0), floor (0, -1, -1) ahead.
func test_floor_placement_looking_ahead() -> bool:
	await _stand_at_edge()
	check(player.is_on_floor(), "player is on the floor")
	await _look(-0.4, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.FLOOR)
	check_eq(p.get("pos"), Vector3(0, -1, -2), "floor goes past the floor ahead")
	return true


func test_ramp_placement_looking_down() -> bool:
	await _look(-0.5, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.RAMP)
	check_eq(p.get("pos"), Vector3(0, 0, -1), "ramp sits on the aimed floor")
	check_eq(p.get("dir"), PlacementRulesTests.NORTH, "ramp faces the player's direction")
	await _look(-0.5, PI / 2)  # turn to face west (-X)
	p = player.build_controller.placement_to_build(BuildController.RAMP)
	check_eq(p.get("dir"), Vector3(-1, 0, 0), "ramp turns with the player")
	return true


func test_preview_follows_build_tool() -> bool:
	await _stand_at_edge()
	await _look(-0.4, 0.0)
	player.held_items.equip(HeldItems.BAT)
	await _physics_frames(2)
	check_eq(player.build_controller.preview.shown_kind, "", "no preview with the bat")
	player.held_items.equip(HeldItems.BUILD)
	await _physics_frames(2)
	var preview := player.build_controller.preview
	check_eq(preview.shown_kind, "floor", "preview shows the last piece")
	check(preview.global_position.is_equal_approx(Vector3(0, -1, -2)), "preview sits where the floor would go")
	player.global_position = Vector3(0, -0.6, 0)
	await _physics_frames(30)
	player.build_controller.last_build = BuildController.RAMP
	await _look(-0.5, 0.0)
	check_eq(preview.shown_kind, "ramp", "preview switches to the ramp")
	check(preview.global_position.is_equal_approx(Vector3(0, 0, -1)), "preview sits where the ramp would go")
	return true


func test_no_building_in_the_air() -> bool:
	player.global_position = Vector3(0, 6, 0)
	player.velocity = Vector3.ZERO
	await _look(-0.5, 0.0)
	check(not player.is_on_floor(), "player is airborne")
	check(player.build_controller.placement_to_build(BuildController.FLOOR).is_empty(), "no floor mid-air")
	check(player.build_controller.placement_to_build(BuildController.RAMP).is_empty(), "no ramp mid-air")
	return true


func test_no_building_right_after_landing() -> bool:
	await _stand_at_edge()
	await _look(-0.4, 0.0)
	check(not player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "can build after standing")
	player.build_controller.grounded_time = 0.0  # as if this frame were a bhop landing
	check(player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "no build on the landing frame")
	await _physics_frames(ceili(BuildController.GROUND_TIME_TO_BUILD * Engine.physics_ticks_per_second) + 1)
	check(not player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "build works after the wait")
	return true


# A click builds one piece (it may be inferred, ahead of the crosshair).
# Holding the button builds again only once the player moves or turns, the
# preview is on a new cell and the crosshair is on that cell (not inferred).
func test_holding_build_builds_each_new_cell_once() -> bool:
	await _stand_at_edge()
	await _look(-0.15, 0.0)  # nearly level: the crosshair passes over the next tile
	player.held_items.equip(HeldItems.BUILD)
	await _physics_frames(2)
	var before := _count_buildables()
	check_eq(player.build_controller.drag_build_kind(true), "", "nothing builds while no button is held")
	Input.action_press("floor")
	player._build_now(BuildController.FLOOR)  # what the press does in _input
	await _physics_frames(40)
	check(player.is_buildable_at_location(Vector3(0, -1, -2)), "the click builds at the preview")
	check_eq(_count_buildables() - before, 1, "holding still builds exactly one piece")
	check(player.build_controller.current.get("inferred", false), "that first piece was inferred")
	player.global_position.z -= 1.0  # step onto the next floor: the preview moves on
	await _physics_frames(5)
	check_eq(_count_buildables() - before, 1, "no more inferred pieces during the hold")
	await _look(-0.8, 0.0)  # crosshair on the next tile
	await _physics_frames(5)
	check_eq(_count_buildables() - before, 2, "aiming at a tile while held builds it")
	check(player.is_buildable_at_location(Vector3(0, -1, -3)), "the tile under the crosshair, straight ahead")
	await _physics_frames(40)
	check_eq(_count_buildables() - before, 2, "then nothing more until the player moves again")
	Input.action_release("floor")
	await _physics_frames(2)
	return true


func test_spawns_are_at_opposite_ends() -> bool:
	check(SeedLayout.spawn_cell(1) != SeedLayout.spawn_cell(2), "host and client spawn on different floors")
	check_eq(SeedLayout.opponent_spawn_cell(1), SeedLayout.spawn_cell(2), "the host scores on the client's spawn")
	check_eq(SeedLayout.opponent_spawn_cell(2), SeedLayout.spawn_cell(1), "the client scores on the host's spawn")
	var apart := SeedLayout.spawn_cell(1).distance_to(SeedLayout.spawn_cell(2))
	check(apart >= SeedLayout.LINE_LENGTH - 1, "line length apart")
	return true


# The server decides: the host's player standing on the far end scores once,
# then waits out the respawn countdown back at its own spawn.
func test_landing_on_the_opponent_spawn_scores() -> bool:
	BuildWorld.of(self).apply_snapshot(SeedLayout.pieces())
	check_eq(player.points, 0, "standing on your own spawn floor doesn't score")
	var far := SeedLayout.opponent_spawn_cell(1)
	player.global_position = far + Vector3(0, 0.4, 0)  # how a player really rests on a floor
	player.velocity = Vector3.ZERO
	await _physics_frames(4)
	check_eq(player.points, 1, "standing on the opponent's spawn floor scores")
	check(player.respawn_pending, "the scorer waits out the respawn countdown")
	await _physics_frames(30)
	check_eq(player.points, 1, "it scores once, not every frame")
	check(not PlayerScore.stands_on(far, far + Vector3(0, 1.5, 0), 0.0), "jumping over the floor doesn't score")
	return true


func test_build_quota_and_refund() -> bool:
	var world := BuildWorld.of(self)
	BuildWorld.build_quota = BuildWorld.BUILD_QUOTA
	world.apply_snapshot(SeedLayout.pieces())
	player.global_position = Vector3(5, -0.6, 0)
	var filled: Array[Vector3] = []
	for i in BuildWorld.build_quota + 3:
		var cell := Vector3(5 + i % 3, -1, 1 + i / 3)  # next to the line, inside reach
		player.global_position = cell + Vector3(0, 0.4, 0)
		player.request_floor.rpc_id(1, cell)
		if world.has_piece(cell):
			filled.append(cell)
	check_eq(filled.size(), BuildWorld.build_quota, "the server stops at the quota")
	check_eq(world.quota_left(1), 0, "no builds left")
	player.global_position = filled[0] + Vector3(0, 0.4, 0)
	player.request_deletion.rpc_id(1, filled[0])
	check_eq(world.quota_left(1), 1, "breaking a build gives its slot back")
	player.request_deletion.rpc_id(1, SeedLayout.spawn_cell(1))
	check(world.has_piece(SeedLayout.spawn_cell(1)), "spawn floors can't be broken")
	return true
