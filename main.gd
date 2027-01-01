extends Node3D

## The menu, hosting, joining and leaving.
var session := GameSession.new(self)
## The most players there were at once, for the smoke run (the client quits first).
var _most_players := 0


# Dev launch flags (after "--" on the command line), used by tools/run_host_client.ps1:
#   --host / --join      host, or join this PC, without the menu
#   --join=ADDRESS       join another one
#   --port=NNNN          port to use instead of the default
#   --play               with --host: a person's game, not a dev run (their window settings)
#   --bot=PORT           with --join: the learned bot plays this one (bot_player/bot_player.gd)
#   --smoke-seconds=N    after N seconds print how many players this peer sees, then quit
#   --smoke-build        host and client each build and break a piece through the
#                        normal requests; the smoke run then compares both worlds
#   --smoke-hit          the host swings the bat at the client's player, and the
#                        client reports whether the knockback and damage reached it;
#                        then the client throws its bat at the host, and both report
#                        seeing the bat and the hit; then the client throws a smoke at
#                        the floor and drops one where it stands, and both list the
#                        clouds they see; last the client throws an impulse grenade at
#                        the host's feet, and the host reports being blasted unhurt
#   --smoke-match        host and client play a whole match on the normal arena (shop,
#                        mints, flags, captures) and print what each sees, for the
#                        -Match run to compare (tests/match_smoke.gd)
#   --hitch-test         host, then show everything once and print how long each made
#                        the game stop (tests/hitch_test.gd, tools/hitch_test.ps1)
#   --replay=CLIP --replay-out=OUT   dev only: play a simulator clip headless and
#                        record the state every tick (replay/replay_driver.gd)
# Normal play (no flags) is unchanged.
func _ready() -> void:
	Settings.load_all()
	Keybinds.load_all()
	Settings.apply_graphics(get_window())
	GameSound.start(get_tree())
	var args := OS.get_cmdline_user_args() if not GameSession.launched else PackedStringArray()
	var join_address := "localhost" if "--join" in args else ""
	var replay := false
	for arg: String in args:
		if arg.begins_with("--port="):
			session.port = arg.trim_prefix("--port=").to_int()
		elif arg.begins_with("--join="):
			join_address = arg.trim_prefix("--join=")
		replay = replay or arg.begins_with("--replay=")
	# The menu, not a dev run; --play is a person's game that skips the menu.
	var plain := "--play" in args or not ("--host" in args or join_address or replay)
	if plain and not GameSession.launched and Settings.fullscreen:
		Settings.apply_window(get_window())
	if WarmUp.needed():
		await WarmUp.run(self)
	add_child(session)
	if "--host" in args:
		multiplayer.peer_connected.connect(func(id: int) -> void: print("[net] peer connected: ", id))
		session.host.call_deferred()
	elif join_address:
		multiplayer.connected_to_server.connect(func() -> void: print("[net] connected to server"))
		multiplayer.connection_failed.connect(func() -> void: print("[net] connection failed"))
		session.join.call_deferred(join_address)
	elif not replay:
		session.show_menu()
	GameSession.launched = true
	if "--smoke-build" in args or "--smoke-hit" in args or replay:
		PlayerShopNet.free_items = true  # these runs throw without buying
		SeedLayout.with_line = true  # smoke steps and replay clips use the old line (set before the world exists)
	if "--smoke-match" in args:
		MatchSmoke.start(self, "--host" in args)
	if "--hitch-test" in args:
		HitchTest.start(self)
	if "--smoke-build" in args:
		_smoke_build.call_deferred("--host" in args)
	if "--smoke-hit" in args:
		_smoke_hit.call_deferred("--host" in args)
	for arg: String in args:
		if arg.begins_with("--smoke-seconds="):
			_finish_smoke_run(arg.trim_prefix("--smoke-seconds=").to_float())
	ReplayDriver.start_from_args.call_deferred(self, args)
	BotPlayer.start_from_args(self, args)


func _finish_smoke_run(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout
	var role := "host" if multiplayer.is_server() else "client"
	var now := get_tree().get_nodes_in_group("players").size()
	print("[net] %s sees %d players" % [role, maxi(_most_players, now)])
	var cells: Array[String] = []
	for cell: Vector3 in BuildWorld.of(get_tree()).registry:
		cells.append("%s=%s" % [cell, BuildWorld.of(get_tree()).registry[cell]])
	cells.sort()
	print("[net] %s world: %d pieces, hash %d" % [role, cells.size(), "|".join(cells).hash()])
	var world := BuildWorld.of(get_tree())
	var built := world.has_piece(Vector3(0, -1, 1)) and world.has_piece(_smoke_far_cell(1) + Vector3.BACK)
	var broken := not world.has_piece(Vector3(1, -1, 0)) and not world.has_piece(_smoke_far_cell(4))
	print("[net] %s smoke pieces: built %s, broken %s" % [role, built, broken])
	get_tree().quit()


## The line's floor this many cells before the client's spawn.
func _smoke_far_cell(before: int) -> Vector3:
	return SeedLayout.line_cell(SeedLayout.LINE_LENGTH - 1 - before)


# The host builds and breaks before the client joins (so the client must get the
# changes from the join snapshot); the client builds and breaks after joining.
func _smoke_build(is_host: bool) -> void:
	await get_tree().create_timer(1.0 if is_host else 2.0).timeout
	var me := get_node_or_null(str(multiplayer.get_unique_id())) as Player
	if me == null:
		print("[net] smoke build: no local player")
		return
	if is_host:
		me.request_floor.rpc_id(1, Vector3(0, -1, 1))
		me.request_deletion.rpc_id(1, Vector3(1, -1, 0), true)
	else:
		me.request_floor.rpc_id(1, _smoke_far_cell(1) + Vector3.BACK)
		me.request_deletion.rpc_id(1, _smoke_far_cell(4), true)


# The players spawn at opposite ends of the line, so the host first walks up
# (a teleport) to 1.5 m from the client, facing it, so its swing has the client in its hit area.
func _smoke_hit(is_host: bool) -> void:
	await get_tree().create_timer(4.0 if is_host else 2.0).timeout
	var me := get_node_or_null(str(multiplayer.get_unique_id())) as Player
	if me == null:
		return
	if is_host:
		for other: Node in get_tree().get_nodes_in_group("players"):
			if other != me:
				me.global_position = other.global_position + Vector3(-1.5, 0.2, 0)
				me.rotation.y = SeedLayout.spawn_yaw(SeedLayout.HOST_PEER)
				me.velocity = Vector3.ZERO
		await get_tree().create_timer(0.3).timeout  # let the server see where we stand
		var target := MeleeHitArea.find_target(me)
		print("[net] host swings at %s" % (target.name if target else "nobody"))
		me.perform_attack_attempt(false)
		_smoke_watch_throw(me)
		return
	for i in 600:
		await get_tree().physics_frame
		if me.movement.knockback_timer > 0.0:
			print("[net] client was knocked back")
			await get_tree().create_timer(0.5).timeout  # the server's set_health follows the knockback
			print("[net] client health after the hit: %d" % me.health.current)
			break
	_smoke_throw_at_host(me)


# The client stands 1.5 m behind the host, faces it, and throws its bat.
func _smoke_throw_at_host(me: Player) -> void:
	await get_tree().create_timer(0.5).timeout
	var host_player := get_node_or_null("1") as Player
	if host_player == null:
		return
	me.global_position = host_player.global_position + Vector3(0, 0.2, 1.5)
	me.velocity = Vector3.ZERO
	me.rotation.y = 0.0
	me.camera.rotation.x = 0.0
	await get_tree().create_timer(0.3).timeout  # let the server see where we stand
	me._throw_bat(1.0)
	var saw_bat := false  # it vanishes right after hitting, so watch for it
	for i in 120:
		await get_tree().physics_frame
		saw_bat = saw_bat or me.has_node("ThrownBat")
	print("[net] client sees its thrown bat: %s, fists: %s" % [saw_bat, not me.held_items.has_bat])
	# Back on the line, facing along it, so both smokes land on floors.
	me.global_position = SeedLayout.line_cell(SeedLayout.LINE_LENGTH - 4) + Vector3.UP * 0.4
	me.velocity = Vector3.ZERO
	me.rotation.y = PI * 0.5
	me.camera.rotation.x = -1.2  # at the floor just ahead
	await get_tree().create_timer(0.4).timeout  # let the server see where we stand
	me._throw_smoke(0.0)
	await get_tree().create_timer(1.0).timeout
	me._drop_smoke()
	await get_tree().create_timer(0.8).timeout
	print("[net] client clouds: %s (smokes left %d)" % [_smoke_clouds(), me.held_items.smoke_left])
	while me.movement.respawn_left > 0.0:
		await get_tree().physics_frame  # earlier steps may have dropped us off the line
	await get_tree().create_timer(IMPULSE_SETTLE).timeout  # the host settles on its floor; respawn grace
	# On the line just past the host's floor, facing it, at the floor between us.
	me.global_position = SeedLayout.line_cell(IMPULSE_FLOOR) + Vector3(0.9, 0.4, 0)
	me.velocity = Vector3.ZERO
	me.rotation.y = PI * 0.5
	me.camera.rotation.x = -1.3
	await get_tree().create_timer(0.4).timeout  # let the server see where we stand
	me._throw_impulse(0.0)
	print("[net] client threw an impulse grenade")


## Every smoke cloud this peer shows, as its cells, sorted (for the smoke run).
func _smoke_clouds() -> String:
	var cells: Array[String] = []
	for cloud: Node in find_children("SmokeCloud*", "Node3D", true, false):
		cells.append(str(((cloud as Node3D).global_position + Vector3.DOWN * 0.5).round()))
	cells.sort()
	return ";".join(cells)


# The host reports seeing the client's bat and being hit by it.
func _smoke_watch_throw(me: Player) -> void:
	var start_health := me.health.current
	var saw_bat := false
	for i in 1200:
		await get_tree().physics_frame
		for player: Node in get_tree().get_nodes_in_group("players"):
			saw_bat = saw_bat or (player != me and player.has_node("ThrownBat"))
		if me.health.current < start_health:
			print("[net] host saw the client's thrown bat: %s" % saw_bat)
			print("[net] host was hit by the thrown bat, health %d" % me.health.current)
			await get_tree().create_timer(3.5).timeout  # the client's smokes come next
			print("[net] host clouds: %s" % _smoke_clouds())
			_smoke_watch_impulse(me)
			return


# The host reports being blasted by the client's impulse grenade, and its health.
## The host's bat knockback can drop it off the line: both meet at this line
## floor for the impulse check, once any respawn is over.
const IMPULSE_FLOOR := 10
const IMPULSE_SETTLE := 4.5


func _smoke_watch_impulse(me: Player) -> void:
	while me.movement.respawn_left > 0.0:
		await get_tree().physics_frame
	me.global_position = SeedLayout.line_cell(IMPULSE_FLOOR) + Vector3(0, 0.4, 0)
	me.velocity = Vector3.ZERO
	await get_tree().create_timer(0.5).timeout
	var health_before := me.health.current
	for i in 2400:
		await get_tree().physics_frame
		if me.movement.knockback_timer > 0.0:
			await get_tree().create_timer(0.3).timeout
			print("[net] host was blasted by the impulse grenade, health %d -> %d" % [health_before, me.health.current])
			return


## Host only (and replays): the spawner shows the player to every other peer.
func add_player_character(id: int) -> void:
	var character: Node = preload("res://player.tscn").instantiate()
	character.name = str(id)
	add_child(character, true)
	_most_players = maxi(_most_players, get_tree().get_nodes_in_group("players").size())


## Host only: that peer is gone, and its player with it, on every peer.
func remove_player_character(id: int) -> void:
	var character := get_node_or_null(str(id))
	if character:
		character.queue_free()
