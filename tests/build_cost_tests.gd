class_name BuildCostTests
extends RefCounted

## What building costs and breaking pays: the price over a match, the server's
## side of it and what the builder's own peer refuses to ask for. Run by
## tests/test_runner.gd. The test player "1" is also the server.

const TESTS: Array[String] = [
	"test_price_climbs_to_the_last_one",
	"test_sixty_builds_are_comfortable",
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
func _start(credits: int, seconds := 0.0) -> void:
	PlayerShopNet.free_items = false
	BuildWorld.of(t).apply_snapshot({Vector3(0, -1, 0): "floor"})
	MatchState.of(t).match_time = seconds
	t.player.credits = credits


func test_price_climbs_to_the_last_one() -> bool:
	var prices := MatchRules.BUILD_PRICES
	t.check_eq(MatchRules.build_price(0.0), 1, "as cheap as can be at the start")
	for i in range(1, prices.size()):
		t.check(prices[i] >= prices[i - 1], "never cheaper than before (step %d)" % i)
	t.check_eq(MatchRules.build_price(LATE), prices[-1], "the last price stays")
	var mint_pay := MatchRules.BUILD_PRICE_STEP / MatchRules.MINT_PAY_TIME * MatchRules.MINT_PAY
	t.check(prices[-1] > 2.0 * mint_pay * 4.0, "two mints take over four minutes to pay for one build")
	return true


# Ten builds a minute from the start, holding one mint after the first minute.
func test_sixty_builds_are_comfortable() -> bool:
	var purse := float(ShopRules.START_CREDITS - ShopRules.BAT_PRICE)
	var lowest := purse
	for i in 60:
		var seconds := i * 6.0
		purse -= MatchRules.build_price(seconds)
		if seconds >= 60.0:
			purse += 6.0 / MatchRules.MINT_PAY_TIME * MatchRules.MINT_PAY
		lowest = minf(lowest, purse)
	t.check(lowest >= ShopRules.IMPULSE_PRICE, "sixty builds and a bat leave credits over (%.0f)" % lowest)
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
	t.check(t.player.is_buildable_at_location(NEXT) and t.player.credits == 5 - price, "a floor is paid for")
	t.player.request_floor.rpc_id(1, NEXT)
	t.check_eq(t.player.credits, 5 - price, "a refused one is not")
	t.player.request_ramp.rpc_id(1, NEXT + Vector3(0, 1, -1), Vector3(0, 0, -1))
	t.check_eq(t.player.credits, 5 - 2 * price, "a ramp costs the same")
	t.player.request_floor.rpc_id(1, Vector3(1, -1, 0))
	t.check(not t.player.is_buildable_at_location(Vector3(1, -1, 0)), "no floor without the credits for it")
	t.check_eq(t.player.credits, 1, "and nothing is taken")
	MatchState.of(t).match_time = 500.0
	t.break_piece(t.player, NEXT)
	t.check_eq(t.player.credits, 1 + MatchRules.build_price(500.0), "breaking pays the price of that moment")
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
	t.check_eq(t.player.credits, 0, "with nothing left over")
	return true


func test_breaking_pays_the_breaker_once() -> bool:
	_start(0)
	BuildWorld.of(t).add_piece(NEXT, PlacementRules.FLOOR, 2)
	t.player._server_hit_piece(NEXT, false)
	t.check_eq(t.player.credits, 0, "damaging a piece pays nothing")
	t.player._server_hit_piece(NEXT, false)
	t.check_eq(t.player.credits, 1, "breaking someone else's does")
	t.player._server_hit_piece(NEXT, true)
	t.player._server_hit_piece(SeedLayout.team_spawn_cell(0), true)
	t.check_eq(t.player.credits, 1, "an empty cell and a spawn floor don't")
	return true


func test_client_only_asks_for_what_it_can_pay() -> bool:
	_start(2)
	var builds := t.player.build_controller
	await t._look(-0.8, 0.0)
	t.player.held_items.equip(HeldItems.FLOOR)
	await t._physics_frames(2)
	t.check(builds.can_pay() and not builds.current.is_empty(), "two credits, one floor to build")
	builds._pending[Vector3(9, -1, 9)] = [PlacementRules.FLOOR, Time.get_ticks_msec() + 10000]
	t.check(builds.can_pay(), "one on its way leaves enough for another")
	builds._pending[Vector3(9, -1, 8)] = [PlacementRules.FLOOR, Time.get_ticks_msec() + 10000]
	t.check(not builds.can_pay(), "two on their way don't")
	builds._pending.clear()
	t.player.credits = 0
	await t._physics_frames(2)
	t.check(builds.current.is_empty(), "with no credits nothing would be built")
	t.check_eq(builds.preview.shown_kind, PlacementRules.FLOOR, "but the spot is still outlined")
	var shade := builds.preview._line_mat.albedo_color
	t.check(shade.g < shade.r, "in red")
	t.check(builds.placement_to_build(PlacementRules.FLOOR).is_empty(), "and a press asks for nothing")
	return true


func test_held_button_builds_once_paid() -> bool:
	_start(0)
	await t._look(-0.8, 0.0)
	t.player.held_items.equip(HeldItems.FLOOR)
	await t._physics_frames(2)
	Input.action_press("floor")
	t.player._build_now(BuildController.FLOOR)
	await t._physics_frames(10)
	t.check_eq(BuildWorld.of(t).registry.size(), 1, "holding the button without credits builds nothing")
	t.player._server_pay(1)
	await t._physics_frames(10)
	t.check_eq(BuildWorld.of(t).registry.size(), 2, "it builds as soon as a credit comes in")
	t.check_eq(t.player.credits, 0, "and pays for it")
	Input.action_release("floor")
	await t._physics_frames(2)
	return true


func test_price_on_the_hotbar() -> bool:
	_start(5, 200.0)
	await t.process_frame
	await t.process_frame
	var tags := t.player.player_hud.hotbar._prices
	t.check(not tags.is_empty(), "the build slots show the price")
	for tag in tags:
		t.check(tag.visible and tag._number.text == "2", "a number and nothing else")
		t.check(tag._payable, "not red while it can be paid")
	t.player.credits = 1
	await t.process_frame
	await t.process_frame
	t.check(not tags[0]._payable, "red when it can't")
	return true
