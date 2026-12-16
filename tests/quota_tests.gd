class_name QuotaTests
extends RefCounted

## Build points: 45 each out of 90, height-based costs, refunds to the breaker,
## nothing leaks. Run by tests/test_runner.gd. The test player "1" is also the server.

const TESTS: Array[String] = [
	"test_build_quota_and_refund",
]

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_build_quota_and_refund() -> bool:
	var world := BuildWorld.of(t)
	BuildWorld.build_pool = BuildWorld.BUILD_POOL
	SeedLayout.with_line = true  # the dev line: the cells below stand next to it
	world.apply_snapshot(SeedLayout.pieces())
	world.reset_points()
	t.check_eq(BuildWorld.build_cost(Vector3(0, -1, 0)), 1, "the line's layer costs 1")
	t.check_eq(BuildWorld.build_cost(Vector3(0, 0, 0)), 1, "so does the next")
	t.check_eq(BuildWorld.build_cost(Vector3(0, 1, 0)), 2, "the 3rd and 4th layers cost 2")
	t.check_eq(BuildWorld.build_cost(Vector3(0, 2, 0)), 2, "(4th)")
	t.check_eq(BuildWorld.build_cost(Vector3(0, 3, 0)), 3, "the 5th costs 3")
	t.check_eq(BuildWorld.build_cost(Vector3(0, -3, 0)), 1, "below the line costs 1")
	t.check_eq(world.quota_left(1), 45, "each player starts with half of 90")
	t.check_eq(world.quota_left(2), 45, "both of them")
	t.check_eq(world.quota_left(3), 0, "a third player gets nothing: the game total stays 90")
	world.add_piece(Vector3(4, -1, 1), PlacementRules.FLOOR, 2)
	world.add_piece(Vector3(4, 1, 1), PlacementRules.FLOOR, 2)
	t.check_eq(world.quota_left(2), 42, "the opponent paid 1 + 2")
	var filled: Array[Vector3] = []
	for i in 48:
		var cell := Vector3(5 + i % 3, -1, 1 + i / 3)  # next to the line, inside reach
		t.player.global_position = cell + Vector3(0, 0.4, 0)
		t.player.request_floor.rpc_id(1, cell)
		if world.has_piece(cell):
			filled.append(cell)
	t.check_eq(filled.size(), 45, "the server stops when your points run out")
	t.check_eq(world.quota_left(1), 0, "no points left, and never below 0")
	t.check_eq(_points_in_game(world), 90, "points held + points built = 90")
	t.player.global_position = Vector3(4, -0.6, 1)
	t.break_piece(t.player, Vector3(4, -1, 1))
	t.check_eq(world.quota_left(1), 1, "breaking the opponent's build gives you its cost")
	t.check(not world.can_afford(1, Vector3(9, 1, 1)), "1 point can't pay for a 2-point build")
	t.player.global_position = Vector3(4, 1.4, 1)
	t.break_piece(t.player, Vector3(4, 1, 1))
	t.check_eq(world.quota_left(1), 3, "a 3rd-layer build gives back 2")
	t.check(world.can_afford(1, Vector3(9, 1, 1)), "now it can")
	t.player.global_position = filled[0] + Vector3(0, 0.4, 0)
	t.break_piece(t.player, filled[0])
	t.check_eq(world.quota_left(1), 4, "breaking your own gives it back too")
	var line_cell := Vector3(3, -1, 0)
	t.player.global_position = line_cell + Vector3(0, 0.4, 0)
	t.break_piece(t.player, line_cell)
	t.check_eq(world.quota_left(1), 4, "breaking the starting line gives nothing")
	t.player.request_floor.rpc_id(1, line_cell)
	t.check(world.has_piece(line_cell), "the line can be rebuilt")
	t.check_eq(world.quota_left(1), 4, "for free: points can't leak through the line")
	t.check_eq(_points_in_game(world), 90, "still 90 in all")
	t.break_piece(t.player, SeedLayout.spawn_cell(1))
	t.check(world.has_piece(SeedLayout.spawn_cell(1)), "spawn floors can't be broken")
	SeedLayout.with_line = false
	t.check(not SeedLayout.is_seed_cell(line_cell), "without the dev line, that cell costs points")
	t.check(SeedLayout.is_seed_cell(SeedLayout.spawn_cell(2)), "spawn floors are still free")
	return true


# Points the players hold plus what their standing builds cost.
func _points_in_game(world: BuildWorld) -> int:
	var total := 0
	for peer: int in world.balances:
		total += world.balances[peer]
	for cell: Vector3 in world.owners:
		total += BuildWorld.build_cost(cell)
	return total
