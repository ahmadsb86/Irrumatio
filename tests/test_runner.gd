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

const TESTS: Array[String] = [
	"test_snap_axis",
	"test_seed_layout_spawns_every_piece",
	"test_ramp_rotation_round_trip",
	"test_server_rejects_out_of_reach_floor",
	"test_server_accepts_in_reach_floor",
	"test_server_rejects_out_of_reach_deletion",
	"test_original_floor_placement_from_ground",
	"test_original_ramp_placement_from_ground",
	"test_no_building_in_the_air",
]

var passed := 0
var failed := 0
var player: Player


func _initialize() -> void:
	await process_frame  # root joins the tree on the first frame
	for t: String in TESTS:
		await _reset_world()
		var ok: Variant = await call(t)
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
	player = (load("res://player.tscn") as PackedScene).instantiate() as Player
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
	player.request_floor(player.global_position + Vector3(20, 0, 0))
	check_eq(player.building_registry.size(), before, "far floor request ignored")
	return true


func test_server_accepts_in_reach_floor() -> bool:
	var target := Vector3(0, -1, 3)
	player.request_floor(target)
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
		player.request_deletion(far_piece.get_path())
		await process_frame
		check(is_instance_valid(far_piece) and not far_piece.is_queued_for_deletion(), "far deletion ignored")
	return true


# Standing on floor (0, -1, 0), looking north and down at floor (0, -1, -1).
func test_original_floor_placement_from_ground() -> bool:
	check(player.is_on_floor(), "player is on the floor")
	await _look(-0.5, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.FLOOR)
	check_eq(p.get("pos"), Vector3(0, -1, -2), "floor goes past the aimed floor")
	return true


func test_original_ramp_placement_from_ground() -> bool:
	await _look(-0.5, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.RAMP)
	check_eq(p.get("pos"), Vector3(0, 0, -1), "ramp sits on the aimed floor")
	check_eq(p.get("dir"), Vector3(0, 0, 1), "ramp foot on the aimed edge")
	return true


func test_no_building_in_the_air() -> bool:
	player.global_position = Vector3(0, 6, 0)
	player.velocity = Vector3.ZERO
	await _look(-0.5, 0.0)
	check(not player.is_on_floor(), "player is airborne")
	check(player.build_controller.placement_to_build(BuildController.FLOOR).is_empty(), "no floor mid-air")
	check(player.build_controller.placement_to_build(BuildController.RAMP).is_empty(), "no ramp mid-air")
	return true
