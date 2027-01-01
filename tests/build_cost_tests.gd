class_name BuildCostTests
extends RefCounted

## What building costs and breaking pays: the price over a match, the server's
## side of it and what the builder's own peer refuses to ask for. Run by
## tests/test_runner.gd. The test player "1" is also the server.

const TESTS: Array[String] = [
	"test_price_climbs_to_the_last_one",
	"test_thirty_builds_are_comfortable",
	"test_the_two_monies_stay_apart",
	"test_clock_starts_with_the_match",
	"test_server_charges_and_pays_back",
	"test_builds_are_conserved_at_the_last_price",
	"test_breaking_pays_the_breaker_once",
	"test_client_only_asks_for_what_it_can_pay",
	"test_held_button_builds_once_paid",
	"test_price_on_the_hotbar",
]

const NEXT := Vector3(0, -1, -1)
const LATE := 100000.0

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# One floor under the player and nothing else, with builds to pay for.
func _start(bricks: int, seconds := 0.0) -> void:
	PlayerShopNet.free_items = false
	BuildWorld.of(t).apply_snapshot({Vector3(0, -1, 0): "floor"})
	MatchState.of(t).match_time = seconds
	t.player.bricks = bricks


# What one held mint brings.
func _bricks_a_second() -> float:
	return MatchRules.MINT_BRICKS / MatchRules.MINT_PAY_TIME / MatchRules.PAYS_PER_BRICK


func test_price_climbs_to_the_last_one() -> bool:
	var prices := MatchRules.BUILD_PRICES
	t.check_eq(MatchRules.build_price(0.0), 1, "as cheap as can be at the start")
	for i in range(1, prices.size()):
		t.check(prices[i] >= prices[i - 1], "never cheaper than before (step %d)" % i)
	t.check_eq(MatchRules.build_price(LATE), prices[-1], "the last price stays")
	var mint_pay := MatchRules.BUILD_PRICE_STEP * _bricks_a_second()
	t.check(prices[-1] > 2.0 * mint_pay * 4.0, "two mints take over four minutes to pay for one build")
	return true


# Thirty builds, evenly spread: in three minutes with one mint held after the first,
# and in two and a half without any.
func test_thirty_builds_are_comfortable() -> bool:
	for run: Array in [[6.0, 1, 20], [5.0, 0, 20]]:
		var gap: float = run[0]
		var purse := float(MatchRules.START_BRICKS)
		var lowest := purse
		for i in 30:
			purse -= MatchRules.build_price(i * gap)
			if i * gap >= 60.0:
				purse += gap * _bricks_a_second() * int(run[1])
			lowest = minf(lowest, purse)
		t.check(lowest >= int(run[2]), "thirty builds with %d mints (lowest %.0f)" % [run[1], lowest])
	return true


func test_the_two_monies_stay_apart() -> bool:
	_start(10, LATE)
	var me := t.player
	me.credits = 1000
	me.request_floor.rpc_id(1, NEXT)
	t.check(not me.is_buildable_at_location(NEXT), "credits don't pay for builds")
	BuildWorld.of(t).add_piece(NEXT, PlacementRules.FLOOR, 2)
	t.break_piece(me, NEXT)
	t.check_eq([me.credits, me.bricks], [1000, 10 + MatchRules.BUILD_PRICES[-1]], "breaking pays bricks only")
	me.credits = 0
	me.buy(HeldItems.SMOKE)
	t.check_eq(ShopRules.pending_count(me.pending, HeldItems.SMOKE), 0, "bricks don't buy from the shop")
	me.bricks = 0
	me._server_mint_paid()
	t.check_eq([me.credits, me.bricks], [MatchRules.MINT_PAY, 0], "a mint pays credits")
	me._server_mint_paid()
	t.check_eq(
		[me.credits, me.bricks], [2 * MatchRules.MINT_PAY, MatchRules.MINT_BRICKS], "every second time a brick too"
	)
	me._server_reset_wallet()
	t.check_eq([me.credits, me.bricks], [ShopRules.START_CREDITS, MatchRules.START_BRICKS], "a match resets both")
	await t.process_frame
	await t.process_frame
	t.check_eq(me.player_hud.bricks_chip._credits, me.bricks, "the bricks have a number of their own on screen")
	return true


func test_clock_starts_with_the_match() -> bool:
	var state := MatchState.of(t)
	await t._physics_frames(5)
	t.check_eq(state.match_time, 0.0, "the price stands still while waiting for an opponent")
	t.player._server_start_match()
	await t._physics_frames(5)
	t.check(state.match_time > 0.0, "and the clock runs once a match has started")
	state.match_time = LATE
	t.player._server_start_match()
	t.check_eq(state.build_price(), MatchRules.BUILD_PRICES[0], "the next match starts cheap again")
	state.match_running = false
	state.match_time = LATE
	t.player.receive_world_state({Vector3(0, -1, 0): "floor"}, {})
	t.check(state.match_running and state.match_time == 0.0, "a joined peer's clock starts with the host's broadcast")
	return true


func test_server_charges_and_pays_back() -> bool:
	_start(5, 200.0)
	var price := t.player.build_price()
	t.check_eq(price, 2, "in the fourth minute")
	t.player.request_floor.rpc_id(1, NEXT)
	t.check(t.player.is_buildable_at_location(NEXT) and t.player.bricks == 5 - price, "a floor is paid for")
	t.player.request_floor.rpc_id(1, NEXT)
	t.check_eq(t.player.bricks, 5 - price, "a refused one is not")
	t.player.request_ramp.rpc_id(1, NEXT + Vector3(0, 1, -1), Vector3(0, 0, -1))
	t.check_eq(t.player.bricks, 5 - 2 * price, "a ramp costs the same")
	t.player.request_floor.rpc_id(1, Vector3(1, -1, 0))
	t.check(not t.player.is_buildable_at_location(Vector3(1, -1, 0)), "no floor without the bricks for it")
	t.check_eq(t.player.bricks, 1, "and nothing is taken")
	MatchState.of(t).match_time = 500.0
	t.break_piece(t.player, NEXT)
	t.check_eq(t.player.bricks, 1 + MatchRules.build_price(500.0), "breaking pays the price of that moment")
	return true


func test_builds_are_conserved_at_the_last_price() -> bool:
	_start(0, LATE)
	BuildWorld.of(t).add_piece(NEXT, PlacementRules.FLOOR, 2)
	t.player.request_floor.rpc_id(1, Vector3(1, -1, 0))
	t.check(not t.player.is_buildable_at_location(Vector3(1, -1, 0)), "nothing can be bought")
	t.break_piece(t.player, NEXT)
	t.player.request_floor.rpc_id(1, Vector3(1, -1, 0))
	t.player.request_floor.rpc_id(1, NEXT)
	t.check(t.player.is_buildable_at_location(Vector3(1, -1, 0)), "one broken pays for one built")
	t.check(not t.player.is_buildable_at_location(NEXT), "and for no more")
	t.check_eq(t.player.bricks, 0, "with nothing left over")
	return true


func test_breaking_pays_the_breaker_once() -> bool:
	_start(0)
	BuildWorld.of(t).add_piece(NEXT, PlacementRules.FLOOR, 2)
	t.player._server_hit_piece(NEXT, false)
	t.check_eq(t.player.bricks, 0, "damaging a piece pays nothing")
	t.player._server_hit_piece(NEXT, false)
	t.check_eq(t.player.bricks, 1, "breaking someone else's does")
	t.player._server_hit_piece(NEXT, true)
	t.player._server_hit_piece(SeedLayout.team_spawn_cell(0), true)
	t.check_eq(t.player.bricks, 1, "an empty cell and a spawn floor don't")
	return true


func test_client_only_asks_for_what_it_can_pay() -> bool:
	_start(2)
	var builds := t.player.build_controller
	await t._look(-0.8, 0.0)
	t.player.held_items.equip(HeldItems.BUILD)
	await t._physics_frames(2)
	t.check(builds.can_pay() and not builds.current.is_empty(), "two bricks, one floor to build")
	builds._pending[Vector3(9, -1, 9)] = [PlacementRules.FLOOR, Time.get_ticks_msec() + 10000]
	t.check(builds.can_pay(), "one on its way leaves enough for another")
	builds._pending[Vector3(9, -1, 8)] = [PlacementRules.FLOOR, Time.get_ticks_msec() + 10000]
	t.check(not builds.can_pay(), "two on their way don't")
	builds._pending.clear()
	t.player.bricks = 0
	await t._physics_frames(2)
	t.check(builds.current.is_empty(), "with no bricks nothing would be built")
	t.check_eq(builds.preview.shown_kind, PlacementRules.FLOOR, "but the spot is still outlined")
	var shade := builds.preview._line_mat.albedo_color
	t.check(shade.g < shade.r, "in red")
	t.check(builds.placement_to_build(PlacementRules.FLOOR).is_empty(), "and a press asks for nothing")
	return true


func test_held_button_builds_once_paid() -> bool:
	_start(0)
	await t._look(-0.8, 0.0)
	t.player.held_items.equip(HeldItems.BUILD)
	await t._physics_frames(2)
	Input.action_press("floor")
	t.player._build_now(BuildController.FLOOR)
	await t._physics_frames(10)
	t.check_eq(BuildWorld.of(t).registry.size(), 1, "holding the button without bricks builds nothing")
	t.player._server_add_bricks(1)
	await t._physics_frames(10)
	t.check_eq(BuildWorld.of(t).registry.size(), 2, "it builds as soon as a brick comes in")
	t.check_eq(t.player.bricks, 0, "and pays for it")
	Input.action_release("floor")
	await t._physics_frames(2)
	return true


func test_price_on_the_hotbar() -> bool:
	_start(5, 200.0)
	await t.process_frame
	await t.process_frame
	var tag := t.player.player_hud.hotbar._price
	t.check(tag.visible and tag._number.text == "2", "the build slot shows the price, a number and nothing else")
	t.check(tag._payable, "not red while it can be paid")
	t.player.bricks = 1
	await t.process_frame
	await t.process_frame
	t.check(not tag._payable, "red when it can't")
	return true
