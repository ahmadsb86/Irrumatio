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
	"test_ramp_rotation_round_trip",
	"test_server_rejects_out_of_reach_floor",
	"test_server_accepts_in_reach_floor",
	"test_server_rejects_out_of_reach_deletion",
	"test_rules_floor_extends_floor",
	"test_rules_nothing_without_support",
	"test_rules_ramp_faces_player",
	"test_rules_ramp_chain_needs_same_facing",
	"test_rules_closest_spot_wins",
	"test_rules_skip_own_cell",
	"test_ramp_yaw_matches_spawn",
	"test_floor_placement_looking_ahead",
	"test_ramp_placement_looking_down",
	"test_no_building_in_the_air",
	"test_no_building_right_after_landing",
	"test_preview_follows_build_tool",
]

var passed := 0
var failed := 0
var player: Player


func _initialize() -> void:
	await process_frame  # root joins the tree on the first frame
	var sync_tests := BuildSyncTests.new(self)
	var all: Array[String] = TESTS.duplicate()
	all.append_array(BuildSyncTests.TESTS)
	for t: String in all:
		await _reset_world()
		var target: Object = sync_tests if t in BuildSyncTests.TESTS else self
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


# Fresh player (named "1") on the seed arena, standing still on floor (0, -1, 0).
func _reset_world() -> void:
	_clear_world()
	await process_frame
	player = PLAYER_SCENE.instantiate() as Player
	player.name = "1"
	root.add_child(player)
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
	check_eq(player.building_registry.size(), SeedLayout.PIECES.size(), "registry matches seed layout")
	check_eq(_count_buildables(), SeedLayout.PIECES.size(), "one node per seed piece")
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


# PlacementRules on hand-made registries. Ray at eye height (y = -0.5) above floor y = -1.
const NORTH := Vector3(0, 0, -1)
const EAST := Vector3(1, 0, 0)
const EYE := Vector3(0, -0.5, 0)
const REACH := 1.8


func test_rules_floor_extends_floor() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	var p := PlacementRules.find_placement("floor", EYE, NORTH, REACH, NORTH, reg)
	check_eq(p.get("pos"), Vector3(0, -1, -1), "floor continues the floor ahead")
	return true


func test_rules_nothing_without_support() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	# Looking up: the ray only passes cells nothing could attach to.
	var up := Vector3(0, 0.8, -0.6).normalized()
	check(PlacementRules.find_placement("floor", EYE, up, REACH, NORTH, reg).is_empty(), "no floor in the air")
	check(PlacementRules.find_placement("ramp", EYE, up, REACH, NORTH, reg).is_empty(), "no ramp in the air")
	check(PlacementRules.find_placement("floor", EYE, NORTH, REACH, NORTH, {}).is_empty(), "nothing to attach to")
	return true


func test_rules_ramp_faces_player() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	for facing: Vector3 in [NORTH, EAST]:
		var p := PlacementRules.find_placement("ramp", EYE, facing, REACH, facing, reg)
		check_eq(p.get("pos"), Vector3(0, 0, 0) + facing, "ramp starts at the floor edge (%s)" % facing)
		check_eq(p.get("dir"), facing, "ramp rises the way the player faces (%s)" % facing)
	return true


func test_rules_ramp_chain_needs_same_facing() -> bool:
	var reg := {Vector3(0, 0, -1): "ramp:0,0,-1"}
	var eye := Vector3(0, 0.5, -1)  # standing on the ramp's high end
	var p := PlacementRules.find_placement("ramp", eye, NORTH, REACH, NORTH, reg)
	check_eq(p.get("pos"), Vector3(0, 1, -2), "ramp continues upward when facing the same way")
	check(PlacementRules.find_placement("ramp", eye, EAST, REACH, EAST, reg).is_empty(), "no sideways ramp chain")
	return true


func test_rules_closest_spot_wins() -> bool:
	var reg := {Vector3(0, -1, 0): "floor", Vector3(0, -1, -1): "floor"}
	var p := PlacementRules.find_placement("floor", EYE, NORTH, REACH, NORTH, reg)
	check_eq(p.get("pos"), Vector3(0, -1, -2), "first free spot along the ray")
	check_eq(PlacementRules.find_placement("floor", EYE, NORTH, 0.9, NORTH, reg), {}, "nothing within reach")
	return true


func test_rules_skip_own_cell() -> bool:
	var reg := {Vector3(0, -1, 0): "floor"}
	var down := Vector3(0, -1, -0.05).normalized()
	var p := PlacementRules.find_placement("ramp", EYE, down, REACH, NORTH, reg)
	check(p.get("pos") != Vector3(0, 0, 0), "no ramp in the player's own cell")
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
	check(player.is_on_floor(), "player is on the floor")
	await _look(0.0, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.FLOOR)
	check_eq(p.get("pos"), Vector3(0, -1, -2), "floor goes past the floor ahead")
	return true


func test_ramp_placement_looking_down() -> bool:
	await _look(-0.5, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.RAMP)
	check_eq(p.get("pos"), Vector3(0, 0, -1), "ramp sits on the aimed floor")
	check_eq(p.get("dir"), NORTH, "ramp faces the player's direction")
	await _look(-0.5, PI / 2)  # turn to face west (-X)
	p = player.build_controller.placement_to_build(BuildController.RAMP)
	check_eq(p.get("dir"), Vector3(-1, 0, 0), "ramp turns with the player")
	return true


func test_preview_follows_build_tool() -> bool:
	await _look(0.0, 0.0)
	player.held_items.equip(HeldItems.BAT)
	await _physics_frames(2)
	check_eq(player.build_controller.preview.shown_kind, "", "no preview with the bat")
	player.held_items.equip(HeldItems.BUILD)
	await _physics_frames(2)
	var preview := player.build_controller.preview
	check_eq(preview.shown_kind, "floor", "preview shows the last piece")
	check(preview.global_position.is_equal_approx(Vector3(0, -1, -2)), "preview sits where the floor would go")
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
	await _look(0.0, 0.0)
	check(not player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "can build after standing")
	player.build_controller.grounded_time = 0.0  # as if this frame were a bhop landing
	check(player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "no build on the landing frame")
	await _physics_frames(ceili(BuildController.GROUND_TIME_TO_BUILD * Engine.physics_ticks_per_second) + 1)
	check(not player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "build works after the wait")
	return true
