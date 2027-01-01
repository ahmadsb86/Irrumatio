class_name MatchTests
extends RefCounted

## Capture the flag, mints, the match's start and end, and the server's side of
## the shop. Run by tests/test_runner.gd. The test player "1" is the server and
## the host's team; a second player "2" stands in for the other team.

const TESTS: Array[String] = [
	"test_grabbing_and_returning_the_flag_scores",
	"test_flag_is_taken_from_any_of_its_floors",
	"test_dead_carrier_drops_the_flag",
	"test_dropped_flag_goes_home",
	"test_flag_falls_with_its_floor",
	"test_mint_needs_your_own_connected_builds",
	"test_mint_through_ramps_and_other_mints",
	"test_mint_connects_to_any_flag_floor",
	"test_first_team_keeps_a_mint_until_cut",
	"test_held_mint_pays_its_team",
	"test_fifth_capture_ends_the_match",
	"test_server_sells_and_equips",
]

const HOST := 0
const FAR := 1
const NOBODY := MatchRules.NO_TEAM
const FLOOR := PlacementRules.FLOOR
## A standing body's centre above the ground.
const STANDING := Vector3(0, 0.4, 0)
const EAST := Vector3(1, 0, 0)

var t: TestRunner
var state: MatchState
var world: BuildWorld


func _init(runner: TestRunner) -> void:
	t = runner


func _start() -> void:
	state = MatchState.of(t)
	world = BuildWorld.of(t)
	world.apply_snapshot(SeedLayout.pieces())
	await _stand(SeedLayout.team_spawn_cell(HOST))


func _stand(cell: Vector3) -> void:
	t.player.global_position = cell + STANDING
	t.player.velocity = Vector3.ZERO
	await t._physics_frames(4)


func _opponent(cell: Vector3) -> Player:
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	other.set_physics_process(false)
	other.synchronizer.set_multiplayer_authority(1)  # this test's peer owns it, so its RPCs arrive
	other.global_position = cell + STANDING
	other.sync_position = other.global_position
	return other


func test_grabbing_and_returning_the_flag_scores() -> bool:
	await _start()
	t.check_eq(state.flag_state[HOST], MatchState.Flag.HOME, "your own flag at home is left alone")
	await _stand(SeedLayout.team_spawn_cell(FAR))
	t.check_eq(state.flag_state[FAR], MatchState.Flag.CARRIED, "touching their flag takes it")
	t.check_eq(state.carried_by(1), FAR, "by this player")
	t.check_eq(t.player.points, 0, "reaching their spawn scores nothing")
	await _stand(SeedLayout.team_spawn_cell(HOST))
	t.check_eq(t.player.points, 1, "bringing it home scores")
	t.check_eq(state.flag_state[FAR], MatchState.Flag.HOME, "their flag is home again")
	t.check(t.player.respawn_pending, "everyone starts again from their spawn")
	await t._physics_frames(20)
	t.check_eq(t.player.points, 1, "it scores once")
	return true


func test_flag_is_taken_from_any_of_its_floors() -> bool:
	await _start()
	var row := SeedLayout.flag_cells(FAR)
	var zs := row.map(func(cell: Vector3) -> float: return cell.z)
	t.check_eq(zs, [-4.0, -2.0, 0.0, 2.0, 4.0], "five floors, one empty cell between")
	for cell in row:
		t.check(world.has_piece(cell), "there is a floor at %s" % cell)
		t.player._server_hit_piece(cell, true)
		t.check(world.has_piece(cell), "that can't be broken")
		await _stand(cell)
		t.check_eq(state.carried_by(1), FAR, "the flag is taken from %s" % cell)
		await _stand(SeedLayout.flag_cells(HOST)[0])
		t.check_eq(t.player.points, 0, "only the spawn floor scores, not the rest of the row")
		var other := _opponent(row[0] if cell != row[0] else row[1])
		other.name = "3"
		await t._physics_frames(4)
		t.check_eq(state.flag_carrier[FAR], 1, "it is one flag: the rest of the row is empty")
		other.free()
		t.player._server_send_flag_home(FAR)
	return true


func test_dead_carrier_drops_the_flag() -> bool:
	await _start()
	var spot := Vector3(12, -1, 0)
	world.add_piece(spot, FLOOR, 1)
	await _stand(SeedLayout.team_spawn_cell(FAR))
	await _stand(spot)
	t.player._take_hit_damage(PlayerHealth.MAX_HEALTH)
	t.check_eq(state.flag_state[FAR], MatchState.Flag.DROPPED, "dying lets go of it")
	t.check_eq(state.flag_position[FAR], spot, "it lies on the floor below")
	await t._physics_frames(4)
	t.check_eq(state.flag_state[FAR], MatchState.Flag.DROPPED, "a dead player doesn't pick it up again")
	var other := _opponent(spot)
	await t._physics_frames(4)
	t.check_eq(state.flag_state[FAR], MatchState.Flag.HOME, "its own team sends it home by touching it")
	other.free()
	return true


func test_dropped_flag_goes_home() -> bool:
	await _start()
	var spot := Vector3(12, -1, 0)
	world.add_piece(spot, FLOOR, 1)
	t.player.set_flag(FAR, MatchState.Flag.DROPPED, 0, spot, 0.1)
	await t._physics_frames(30)
	t.check_eq(state.flag_state[FAR], MatchState.Flag.HOME, "by itself once its time is up")
	t.player.set_flag(FAR, MatchState.Flag.CARRIED, 1, Vector3.ZERO, 0.0)
	t.player.sync_position = Vector3(12, 3, 9)
	t.player._server_drop_flag()
	t.check_eq(state.flag_state[FAR], MatchState.Flag.HOME, "at once when let go over the void")
	return true


func test_flag_falls_with_its_floor() -> bool:
	await _start()
	var low := Vector3(12, -1, 0)
	var high := Vector3(12, 2, 0)
	world.add_piece(low, FLOOR, 1)
	world.add_piece(high, FLOOR, 1)
	t.player.set_flag(FAR, MatchState.Flag.DROPPED, 0, high, 10.0)
	await t._physics_frames(3)
	t.check_eq(state.flag_position[FAR], high, "it stays while its floor does")
	world.remove_piece(high)
	await t._physics_frames(3)
	t.check_eq(state.flag_position[FAR], low, "then lands on the one below")
	t.check(state.flag_return_left[FAR] < 10.0, "its time keeps running")
	world.remove_piece(low)
	await t._physics_frames(3)
	t.check_eq(state.flag_state[FAR], MatchState.Flag.HOME, "nothing below: it goes home")
	var ramp := {Vector3(0, 1, 0): BuildWorld.ramp_type(EAST)}
	var on_low_end := Vector3(-0.4, 0.5, 0)
	t.check_eq(MatchRules.resting_place(on_low_end, ramp), Vector3(0, 0.5, 0), "on a ramp: halfway up")
	return true


# A path of floors from the host's spawn to its first mint, nine along and five across.
func _path(builder: int) -> Array[Vector3]:
	var cells: Array[Vector3] = []
	for x in range(1, 10):
		cells.append(Vector3(x, -1, 0))
	for z in range(1, 5):
		cells.append(Vector3(9, -1, -z))
	for cell in cells:
		world.add_piece(cell, FLOOR, builder)
	return cells


func test_mint_needs_your_own_connected_builds() -> bool:
	await _start()
	var mint := SeedLayout.HOST_MINTS[0]
	t.check_eq(state.mint_owner.size(), 5, "five mints")
	var spawns := SeedLayout.team_spawn_cell(HOST) + SeedLayout.team_spawn_cell(FAR)
	t.check_eq(SeedLayout.CENTRE_MINT, spawns * 0.5 + Vector3.UP, "one in the very middle, a level up")
	t.check(not world.has_piece(Vector3(11, -1, 0)) and world.has_piece(mint), "they are floors")
	var cells := _path(2)
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], NOBODY, "the other team's builds from your spawn don't count")
	for cell in cells:
		world.remove_piece(cell)
	_path(1)
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], HOST, "your own do")
	world.remove_piece(cells[3])
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], NOBODY, "cutting the path anywhere loses it")
	t.player._server_hit_piece(mint, true)
	t.check(world.has_piece(mint), "a mint can't be broken")
	return true


func test_mint_through_ramps_and_other_mints() -> bool:
	var start := SeedLayout.team_spawn_cell(HOST)
	var up := BuildWorld.ramp_type(EAST)
	var down := BuildWorld.ramp_type(-EAST)
	var mint := start + EAST * 5
	var registry := {
		start: FLOOR,
		start + EAST + Vector3.UP: up,
		start + EAST * 2 + Vector3.UP * 2: up,
		start + EAST * 3 + Vector3.UP * 2: FLOOR,
		start + EAST * 4 + Vector3.UP * 2: down,
		start + EAST * 5 + Vector3.UP: down,
		mint: FLOOR,
		mint + EAST: FLOOR,
		mint + EAST * 2: FLOOR,
	}
	var owners: Dictionary = {}
	for cell: Vector3 in registry:
		owners[cell] = 1
	var second := mint + EAST * 2
	owners.erase(start)
	owners.erase(mint)
	owners.erase(second)
	var held := {mint: NOBODY, second: NOBODY}
	var now := MintNetwork.settle(registry, owners, held)
	t.check_eq(now[mint], HOST, "up two ramps, over a floor and down again")
	t.check_eq(now[second], HOST, "and on through the first mint")
	registry[start + EAST * 2 + Vector3.UP * 2] = down
	t.check_eq(MintNetwork.settle(registry, owners, held)[mint], NOBODY, "ramps facing apart don't connect")
	return true


func test_mint_connects_to_any_flag_floor() -> bool:
	await _start()
	var mint := SeedLayout.HOST_MINTS[0]  # (9, -1, -5)
	world.add_piece(Vector3(0, -1, -5), FLOOR, 1)
	for x in range(1, 9):
		world.add_piece(Vector3(x, -1, -5), FLOOR, 1)
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], HOST, "from the last floor of the row")
	world.remove_piece(Vector3(0, -1, -5))
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], NOBODY, "until it is cut there")
	return true


func test_first_team_keeps_a_mint_until_cut() -> bool:
	await _start()
	var mint := SeedLayout.HOST_MINTS[1]  # (16, -1, 6)
	for z in range(1, 7):
		world.add_piece(Vector3(0, -1, z), FLOOR, 1)
	for x in range(1, 16):
		world.add_piece(Vector3(x, -1, 6), FLOOR, 1)
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], HOST, "the host's team connects it first")
	for z in range(1, 7):
		world.add_piece(Vector3(40, -1, z), FLOOR, 2)
	for x in range(17, 40):
		world.add_piece(Vector3(x, -1, 6), FLOOR, 2)
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], HOST, "and keeps it when the other team arrives")
	world.remove_piece(Vector3(4, -1, 6))
	await t._physics_frames(3)
	t.check_eq(state.mint_owner[mint], FAR, "cut off, it goes to the team still connected")
	return true


func test_held_mint_pays_its_team() -> bool:
	await _start()
	var other := _opponent(SeedLayout.team_spawn_cell(FAR))
	var before := t.player.credits
	_path(1)
	await t._physics_frames(3)
	state.mint_clock[SeedLayout.HOST_MINTS[0]] = MatchRules.MINT_PAY_TIME - 0.01
	await t._physics_frames(5)
	t.check_eq(t.player.credits, before + MatchRules.MINT_PAY, "its pay when its time comes round")
	t.check_eq(other.credits, before, "nothing for the other team")
	await t._physics_frames(30)
	t.check_eq(t.player.credits, before + MatchRules.MINT_PAY, "and no more until the next time")
	other.free()
	return true


func test_fifth_capture_ends_the_match() -> bool:
	await _start()
	world.add_piece(Vector3(1, -1, 0), FLOOR, 1)
	t.player.points = MatchRules.CAPTURES_TO_WIN - 1
	t.player.credits = 3
	t.player._server_capture(t.player)
	t.check_eq(state.winner(), HOST, "the fifth capture wins")
	await t._physics_frames(ceili(MatchRules.WIN_TIME * Engine.physics_ticks_per_second) + 10)
	t.check_eq(state.winner(), NOBODY, "then a new match starts")
	t.check_eq(t.player.points, 0, "from zero")
	t.check_eq(t.player.credits, ShopRules.START_CREDITS, "with the starting credits")
	t.check(t.player.has_bat, "and the bat")
	t.check(not world.has_piece(Vector3(1, -1, 0)), "on a clean arena")
	t.check(t.player.movement.respawn_left <= 0.0, "and no wait to buy first")
	return true


func test_server_sells_and_equips() -> bool:
	PlayerShopNet.free_items = false
	var me := t.player
	var slides := ShopRules.MAX_SLIDES
	me.credits = ShopRules.IMPULSE_PRICE + 2 * ShopRules.SMOKE_PRICE
	me.credits += slides * ShopRules.SLIDE_PRICE
	me._server_equip()
	t.check(me.has_bat and me.smoke_left == 0 and me.impulse_left == 0, "nothing bought: just the bat")
	for item: String in [HeldItems.IMPULSE, HeldItems.SMOKE, HeldItems.SMOKE, HeldItems.SMOKE]:
		me.buy(item)
	for i in slides + 1:
		me.buy(ShopRules.SLIDE)
	t.check_eq(me.credits, 0, "an impulse, two smokes and the slides; one more smoke or slide is refused")
	t.check(me.smoke_left == 0 and me.impulse_left == 0, "nothing arrives before the next spawn")
	me.refund(HeldItems.SMOKE)
	me.refund(HeldItems.IMPULSE)
	var back := ShopRules.SMOKE_PRICE + ShopRules.IMPULSE_PRICE
	t.check_eq(me.credits, back, "what hasn't been spawned with can go back")
	me._server_equip()
	t.check_eq(me.movement.slide.left, slides, "and the slides are ready")
	t.check_eq([me.smoke_left, me.impulse_left], [1, 0], "and one smoke")
	me.has_bat = false  # thrown
	me._server_equip()
	t.check(me.has_bat and me.held_items.has_bat, "the bat comes back every life")
	t.check_eq([me.smoke_left, me.movement.slide.left], [0, 0], "unused grenades and slides don't")
	return true
