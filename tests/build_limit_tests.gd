class_name BuildLimitTests
extends RefCounted

## Building (free in these runs) is limited in height: from the spawn floors' level up
## to PlacementRules.BUILD_LEVELS above it. Run by tests/test_runner.gd. The
## test player "1" is also the server.

const TESTS: Array[String] = [
	"test_height_limit",
	"test_server_enforces_height_limit",
	"test_building_never_runs_out",
]

const EAST := Vector3(1, 0, 0)
const SPAWN_Y := SeedLayout.LINE_Y
const TOP_Y := SeedLayout.LINE_Y + PlacementRules.BUILD_LEVELS

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_height_limit() -> bool:
	var floor_at := func(y: int) -> bool: return PlacementRules.in_height_limit("floor", Vector3(0, y, 0))
	var ramp_at := func(y: int) -> bool: return PlacementRules.in_height_limit("ramp", Vector3(0, y, 0))
	t.check(floor_at.call(SPAWN_Y), "a floor at spawn level")
	t.check(not floor_at.call(SPAWN_Y - 1), "no floor below spawn")
	t.check(floor_at.call(TOP_Y), "a floor four levels up")
	t.check(not floor_at.call(TOP_Y + 1), "no floor five levels up")
	t.check(ramp_at.call(SPAWN_Y + 1), "a ramp standing on spawn level")
	t.check(not ramp_at.call(SPAWN_Y), "no ramp leading down below spawn")
	t.check(ramp_at.call(TOP_Y), "a ramp up to the top level")
	t.check(not ramp_at.call(TOP_Y + 1), "no ramp past it")
	return true


func test_server_enforces_height_limit() -> bool:
	var world := BuildWorld.of(t)
	world.apply_snapshot({Vector3(0, SPAWN_Y, 0): "floor", Vector3(5, TOP_Y, 0): "floor"})
	t.player.global_position = Vector3(0, SPAWN_Y + 0.4, 0)
	t.player.request_ramp.rpc_id(1, Vector3(0, SPAWN_Y, 0) - EAST, EAST)
	t.check_eq(world.registry.size(), 2, "the server refuses a ramp down from the spawn floor")
	t.player.global_position = Vector3(5, TOP_Y + 0.4, 0)
	t.player.request_ramp.rpc_id(1, Vector3(5, TOP_Y + 1, 0) + EAST, EAST)
	t.check_eq(world.registry.size(), 2, "and a ramp past the top level")
	t.player.request_floor.rpc_id(1, Vector3(5, TOP_Y, 0) + EAST)
	t.check_eq(world.registry.size(), 3, "but the top level itself can be extended")
	return true


func test_building_never_runs_out() -> bool:
	var world := BuildWorld.of(t)
	world.apply_snapshot({Vector3(0, SPAWN_Y, 0): "floor"})
	for i in 200:
		var cell := Vector3(-1 - i % 10, SPAWN_Y, i / 10)  # clear of the flag floors
		t.player.global_position = cell + Vector3(0, 0.4, 0)
		t.player.request_floor.rpc_id(1, cell)
	t.check_eq(world.registry.size(), 201, "two hundred floors in a row, all built")
	t.check_eq(world.owners.size(), 200, "each remembers who built it")
	return true
