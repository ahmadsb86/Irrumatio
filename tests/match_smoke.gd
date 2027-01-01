class_name MatchSmoke
extends Node

## A whole match between two real processes: a host and a client play the script
## below through the normal requests, on the normal arena (main.gd's
## --smoke-match flag, tools/run_host_client.ps1 -Match).
##
## Each peer prints, for the tool to compare:
##   [match] ROLE: NAME = VALUE   what it sees at a point both peers reach;
##                                both must print the same names and values
##   [match] ROLE ok/FAIL: TEXT   a check only this peer can make
##   [match] ROLE done            it got to the end
## A step waits for the state it needs, never for a fixed time; one that never
## comes about is a FAIL that ends the run. It adds no RPCs.

## Never emitted: a failed run stops here while the process quits.
signal stopped

const BUY_TIME := 3.0
const TIMEOUT := 20.0
## A standing body's centre above its floor.
const STANDING := Vector3(0, 0.4, 0)
## For the server to see where a teleported player now stands.
const SETTLE := 0.3
const HOST_TEAM := 0
const CLIENT_TEAM := 1
const MINT := Vector3(31, -1, 5)
## The client's path from its spawn floor (40, -1, 0) to MINT, in building order.
const PATH: Array[Vector3] = [
	Vector3(39, -1, 0),
	Vector3(38, -1, 0),
	Vector3(37, -1, 0),
	Vector3(36, -1, 0),
	Vector3(35, -1, 0),
	Vector3(34, -1, 0),
	Vector3(33, -1, 0),
	Vector3(32, -1, 0),
	Vector3(31, -1, 0),
	Vector3(31, -1, 1),
	Vector3(31, -1, 2),
	Vector3(31, -1, 3),
	Vector3(31, -1, 4),
]
## The piece the host breaks, and the one it stands on to do it.
const CUT := Vector3(31, -1, 2)
const CUT_FROM := Vector3(31, -1, 1)
## Where the client is knocked out, and where the host stands to do it.
const KO_SPOT := Vector3(37, -1, 0)
const HIT_FROM := Vector3(38, -1, 0)
## Well below the floors (m).
const FALLEN := -3.0
## A match starts without credits: the host hands these out, so there is something to buy with.
const PURSE := 100
## What is left after buying a smoke and an impulse.
const AFTER_SHOP := PURSE - ShopRules.SMOKE_PRICE - ShopRules.IMPULSE_PRICE
const START_WALLET := "%d credits, %d bricks, bat true, pending []" % [ShopRules.START_CREDITS, MatchRules.START_BRICKS]
## The bricks left once PATH is built, all within the first price step.
const AFTER_PATH := MatchRules.START_BRICKS - 13
const HIT_PAUSE := 0.45
const MAX_SWINGS := 30

var me: Player
var teleports: TeleportSmoke
var _role := ""
## How often this peer's player has come back from a countdown.
var _respawns := 0


## Starts this peer's half of the script. Call before it connects.
static func start(main: Node, is_host: bool) -> void:
	MatchRules.buy_time = BUY_TIME
	MatchRules.capture_wait = PlayerHealth.RESPAWN_DELAY  # the script plays with the waits on
	var smoke := MatchSmoke.new()
	smoke.name = "MatchSmoke"
	smoke._role = "host" if is_host else "client"
	main.add_child(smoke)
	smoke.teleports = TeleportSmoke.new(smoke)
	if is_host:
		smoke._play_host()
	else:
		smoke._play_client()


# --- The host's script ------------------------------------------------------------


func _play_host() -> void:
	await _until("my player is in", _find_me)
	me.request_floor.rpc_id(1, Vector3(1, -1, 0))  # for the match's start to clear away
	_check("the host built before anyone joined", _world().has_piece(Vector3(1, -1, 0)))
	await _until("the client joins", func() -> bool: return _client() != null)
	await _match_starts("start")
	for p: Player in [me, _client()]:
		p.credits = PURSE
		p._share_wallet()
	me.buy(HeldItems.SMOKE)
	await _until("the client buys", func() -> bool: return _client().credits == AFTER_SHOP)
	await _until("the client gets its credits back", func() -> bool: return _client().credits == PURSE)
	await _until("the client buys again", func() -> bool: return _client().credits == AFTER_SHOP)
	_tell("wallet_before_spawn", _wallet(_client()))
	_check("the client has nothing yet on the server", _items(_client()) == "bat true, impulse 0, smoke 0")
	await _until("the host spawns", func() -> bool: return _respawns == 1)
	await _until("the client is handed its items", func() -> bool: return _client().smoke_left > 0)
	_tell("wallet_after_spawn", _wallet(_client()))
	_tell("items_after_spawn", _items(_client()))

	await _path_pays()
	await _stand_on(CUT_FROM)
	var before := me.bricks
	me.request_deletion.rpc_id(1, CUT, true)
	_check("breaking a floor pays its price of now", me.bricks == before + me.build_price() and me.build_price() > 0)
	await _mint_is_lost()

	await _until("the client takes the flag", _flag_is.bind(MatchState.Flag.CARRIED))
	_tell("flag_taken", _flag_text())
	await _until("the client falls", func() -> bool: return _client().sync_position.y < FALLEN)
	await _until("the client is back up", func() -> bool: return _client().sync_position.y > SeedLayout.LINE_Y)
	_check("where it stood", _is_over_host_flag(_client().sync_position))
	_tell("walked_off", "%s; health %d" % [_flag_text(), _client().health.current])
	await _until("the server gives it what it bought", func() -> bool: return _client().smoke_left == 2)
	_tell("items_after_fall", _items(_client()))
	await _knock_out_client()
	_tell("flag_dropped", _flag_text())
	await _stand_on(SeedLayout.team_spawn_cell(HOST_TEAM))
	await _until("the client lives again", func() -> bool: return not _client().respawn_pending)
	_tell("items_second_life", _items(_client()))
	await teleports.watch_host()
	await _until("the client has the flag again", _flag_is.bind(MatchState.Flag.CARRIED))
	await _captures()


# Swings the bat at the client, back on its spot each time, until it drops the flag.
func _knock_out_client() -> void:
	await _stand_on(HIT_FROM)
	var hits := 0
	for i in MAX_SWINGS:
		await _until("the client stands on its spot", _client_on_spot)
		me.global_position = HIT_FROM + STANDING
		me.rotation.y = PI / 2  # toward -X
		me.camera.rotation.x = 0.0
		await _wait(HIT_PAUSE)
		if MeleeHitArea.find_target(me) == null:
			continue  # an empty swing would hit the floor instead
		me.perform_attack_attempt(false)
		hits += 1
		if not _flag_is(MatchState.Flag.CARRIED):
			break
	_check("three bat hits knock the client out (it took %d)" % hits, hits == 3)
	_check("its health is full for the next life", _client().health.current == PlayerHealth.MAX_HEALTH)


# Over the host's flag floor, where the client stood when it walked off.
func _is_over_host_flag(at: Vector3) -> bool:
	var off := at - SeedLayout.team_spawn_cell(HOST_TEAM)
	return Vector2(off.x, off.z).length() < 0.5


func _client_on_spot() -> bool:
	return _client().sync_position.distance_to(KO_SPOT + STANDING) < 0.2


# --- The client's script ------------------------------------------------------------


func _play_client() -> void:
	await _until("both players are in", func() -> bool: return _find_me() and _host() != null)
	await _match_starts("start")
	await _shop()
	_tell("wallet_before_spawn", _wallet(me))
	_check("the client has nothing in hand yet", _hand() == "bat true, impulse 0, smoke 0")
	await _until("the client spawns", func() -> bool: return _respawns == 1)
	_tell("wallet_after_spawn", _wallet(me))
	_tell("items_after_spawn", _items(me))
	_check("the client's hand holds them", _hand() == _items(me))
	_check("the client isn't told of the host's purchase", _wallet(_host()) == START_WALLET)

	await _build_path()
	await _path_pays()
	await _mint_is_lost()

	await _take_flag()
	_tell("flag_taken", _flag_text())
	var purse := me.credits
	me.buy(HeldItems.SMOKE)
	await _until("the client buys a second smoke", func() -> bool: return me.credits < purse)
	me.global_position = SeedLayout.team_spawn_cell(HOST_TEAM) + Vector3(0.0, FALLEN - 1.0, 1.0)  # walked off
	await _until("the client is back up", func() -> bool: return me.global_position.y > SeedLayout.LINE_Y)
	_check("where it stood", _is_over_host_flag(me.global_position))
	_tell("walked_off", "%s; health %d" % [_flag_text(), me.health.current])
	await _until("it gets what it bought", func() -> bool: return me.smoke_left == 2)
	_tell("items_after_fall", _items(me))
	_check("the client's hand holds them", _hand() == _items(me))
	await _wait(SETTLE)  # the host looks too
	await _hold_spot_until_dead()
	_tell("flag_dropped", _flag_text())
	await teleports.buy()
	await _until("the client spawns again", func() -> bool: return _respawns == 2)
	_tell("items_second_life", _items(me))
	_check("the client's hand holds them", _hand() == _items(me))
	await teleports.play_client()
	await _stand_on(KO_SPOT)
	await _until("the client has the flag again", _flag_is.bind(MatchState.Flag.CARRIED))
	await _captures()


func _shop() -> void:
	await _until("the credits come through", func() -> bool: return me.credits == PURSE)
	me.buy(HeldItems.SMOKE)
	me.buy(HeldItems.IMPULSE)
	await _until("the purchase comes through", func() -> bool: return me.credits == AFTER_SHOP)
	me.refund(HeldItems.SMOKE)
	me.refund(HeldItems.IMPULSE)
	await _until("the refund comes through", func() -> bool: return me.credits == PURSE)
	await _wait(0.1)
	me.buy(HeldItems.IMPULSE)
	me.buy(HeldItems.SMOKE)
	await _until("the second purchase comes through", func() -> bool: return me.credits == AFTER_SHOP)


# Each floor from the one before it, starting on the spawn floor.
func _build_path() -> void:
	var from := SeedLayout.team_spawn_cell(CLIENT_TEAM)
	for cell in PATH:
		await _stand_on(from)
		me.request_floor.rpc_id(1, cell)
		await _until("the floor at %s is built" % cell, func() -> bool: return _world().has_piece(cell))
		from = cell


func _take_flag() -> void:
	await _stand_on(SeedLayout.team_spawn_cell(HOST_TEAM))
	await _until("the client takes the flag", _flag_is.bind(MatchState.Flag.CARRIED))


# Carries the flag to KO_SPOT and goes back there after every push.
func _hold_spot_until_dead() -> void:
	var deadline := Time.get_ticks_msec() + int(TIMEOUT * 2000.0)
	while _flag_is(MatchState.Flag.CARRIED):
		var strayed := me.global_position.distance_to(KO_SPOT + STANDING) > 0.1
		if me.movement.knockback_timer <= 0.0 and strayed:
			me.global_position = KO_SPOT + STANDING
			me.velocity = Vector3.ZERO
		if Time.get_ticks_msec() > deadline:
			await _fail("the client is knocked out")
		await get_tree().physics_frame


# --- Steps both peers watch -------------------------------------------------------


func _is_buying_time() -> bool:
	return me.movement.respawn_left > 0.0 and me.movement.respawn_left <= BUY_TIME


# A new match: a clean arena, no captures, starting credits and time to buy.
func _match_starts(label: String) -> void:
	var clean := func() -> bool: return _world().registry.size() == SeedLayout.pieces().size()
	await _until("the arena is clean", clean)
	await _until("the captures are cleared", func() -> bool: return _client().points == 0)
	# The winner's longer countdown runs on until the new one arrives, the last of the
	# messages that start a match: under load that can be a frame after the others.
	await _until("the buying time starts", _is_buying_time)
	_check("it is the buying time", _is_buying_time())
	_check("the match starts with the starting credits", _wallet(me) == START_WALLET)
	_tell(label, "%s; %s; %s; captures %d" % [_world_text(), _mints_text(), _flag_text(), _client().points])


func _path_pays() -> void:
	await _until("the mint is taken", func() -> bool: return _mint_holder() == CLIENT_TEAM)
	_check("its builds are paid for", _client().bricks >= AFTER_PATH and _client().bricks < MatchRules.START_BRICKS)
	_check("the match clock runs", MatchState.of(get_tree()).match_time > BUY_TIME)
	_tell("build_price", str(me.build_price()))
	_tell("mint_taken", "%s; %s" % [_mints_text(), _world_text()])
	await _until("the mint pays", func() -> bool: return _client().credits == AFTER_SHOP + MatchRules.MINT_PAY)
	_tell("wallet_after_pay", _wallet(_client()))


func _mint_is_lost() -> void:
	await _until("the cut mint is lost", func() -> bool: return _mint_holder() == MatchRules.NO_TEAM)
	_tell("mint_lost", "%s; %s" % [_mints_text(), _world_text()])


# From holding the flag for the first capture to the clean match after the last.
func _captures() -> void:
	for n in range(1, MatchRules.CAPTURES_TO_WIN + 1):
		var came_back := _respawns
		if _role == "client":
			if n > 1:
				await _take_flag()
			await _stand_on(SeedLayout.team_spawn_cell(CLIENT_TEAM))
		await _until("capture %d counts" % n, func() -> bool: return _client().points == n)
		await _until("everyone waits to spawn", func() -> bool: return me.movement.respawn_left > 0.0)
		_tell("capture_%d" % n, "winner %d; %s" % [MatchState.of(get_tree()).winner(), _flag_text()])
		if n < MatchRules.CAPTURES_TO_WIN:
			await _until("everyone spawns again", func() -> bool: return _respawns == came_back + 1)
			await _wait(Player.RESPAWN_SYNC_GRACE + SETTLE)  # until then the server ignores us
	await _match_starts("next_match")
	var spawned := _respawns
	await _until("the next match's players spawn", func() -> bool: return _respawns == spawned + 1)
	_check("without the last match's teleports", TeleportWorld.of(get_tree()).pieces.is_empty())
	_check("with nothing but the bat", _hand() == "bat true, impulse 0, smoke 0")
	print("[match] %s done" % _role)
	if _role == "host":
		await _wait(1.0)  # let the client leave first
	get_tree().quit(0)


# --- What a peer sees, as text ------------------------------------------------------


func _world() -> BuildWorld:
	return BuildWorld.of(get_tree())


func _world_text() -> String:
	var cells: Array[String] = []
	for cell: Vector3 in _world().registry:
		cells.append("%s=%s by %d" % [cell, _world().registry[cell], _world().owners.get(cell, 0)])
	cells.sort()
	return "%d pieces, hash %d" % [cells.size(), "|".join(cells).hash()]


func _mint_holder() -> int:
	return MatchState.of(get_tree()).mint_owner[MINT]


func _mints_text() -> String:
	return "mints %s" % MatchState.of(get_tree()).mint_owner


func _flag_is(state: MatchState.Flag) -> bool:
	return MatchState.of(get_tree()).flag_state[HOST_TEAM] == state


func _flag_text() -> String:
	var state := MatchState.of(get_tree())
	var names: Array = MatchState.Flag.keys()
	var out: Array[String] = []
	for team in MatchRules.TEAMS:
		var carrier := state.flag_carrier[team]
		out.append("%s by %d at %s" % [names[state.flag_state[team]], carrier, state.flag_position[team]])
	return "flags %s" % ", ".join(out)


func _wallet(p: Player) -> String:
	var bought: Array[String] = []
	for item in HeldItems.ORDER:
		if ShopRules.pending_count(p.pending, item) > 0:
			bought.append("%s %d" % [item, ShopRules.pending_count(p.pending, item)])
	return "%d credits, %d bricks, bat %s, pending [%s]" % [p.credits, p.bricks, p.owns_bat, ", ".join(bought)]


func _items(p: Player) -> String:
	return "bat %s, impulse %d, smoke %d" % [p.has_bat, p.impulse_left, p.smoke_left]


# What the first-person hand can use, which the owning peer keeps apart.
func _hand() -> String:
	return (
		"bat %s, impulse %d, smoke %d" % [me.held_items.has_bat, me.held_items.impulse_left, me.held_items.smoke_left]
	)


# --- Helpers ------------------------------------------------------------------------


func _find_me() -> bool:
	if me == null:
		me = get_parent().get_node_or_null(str(multiplayer.get_unique_id())) as Player
		if me:
			me.movement.respawned.connect(func() -> void: _respawns += 1)
	return me != null


func _host() -> Player:
	return get_parent().get_node_or_null(str(SeedLayout.HOST_PEER)) as Player


func _client() -> Player:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if str(node.name).to_int() != SeedLayout.HOST_PEER:
			return node as Player
	return null


func _stand_on(cell: Vector3) -> void:
	me.global_position = cell + STANDING
	me.velocity = Vector3.ZERO
	await _wait(SETTLE)


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _until(what: String, condition: Callable) -> void:
	var deadline := Time.get_ticks_msec() + int(TIMEOUT * 1000.0)
	while not condition.call():
		if Time.get_ticks_msec() > deadline:
			await _fail(what)
		await get_tree().physics_frame


func _fail(what: String) -> void:
	print("[match] %s FAIL: waited in vain until %s" % [_role, what])
	get_tree().quit(1)
	await stopped


func _check(what: String, ok: bool) -> void:
	print("[match] %s %s: %s" % [_role, "ok" if ok else "FAIL", what])


func _tell(key: String, value: String) -> void:
	print("[match] %s: %s = %s" % [_role, key, value])
