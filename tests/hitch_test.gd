class_name HitchTest
extends Node

## Dev only (main.gd's --hitch-test, tools/hitch_test.ps1): hosts a game alone and
## makes everything a match can show appear for the first time, one thing after the
## other, in front of the player. Prints how long the longest frame after each took,
## so a freeze on first use shows up as a number:
##   [hitch] NAME = WORST ms (usually USUAL ms, N programs were not ready)
## Programs not ready belong in WarmUp.
## It calls what the server would broadcast, on this machine only; it adds no RPCs.

## Seconds watched after each thing appears, and frames before it that say what is usual.
const WATCH := 0.7
const USUAL_FRAMES := 60
## Seconds of play before the first thing appears.
const SETTLE := 5.0
const FAR := 1_000_000
const ENEMY := 2
const LOOK := Vector2(-90.0, -28.0)

var me: Player
var _main: Node
var _last := 0
var _worst := 0
var _recent: Array[int] = []


static func start(main: Node) -> void:
	PlayerShopNet.free_items = true
	if "--cost-test" in OS.get_cmdline_user_args():
		CostTest.start(main)
		return
	if "--match-bench" in OS.get_cmdline_user_args():
		MatchBench.start(main)
		return
	var test := HitchTest.new()
	test.name = "HitchTest"
	test._main = main
	main.add_child(test)
	test._run()


func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if _last > 0:
		_worst = maxi(_worst, now - _last)
		_recent.append(now - _last)
		if _recent.size() > USUAL_FRAMES:
			_recent.pop_front()
	_last = now
	if me:
		me.rotation.y = deg_to_rad(LOOK.x)
		me.camera.rotation.x = deg_to_rad(LOOK.y)


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	await get_tree().process_frame
	while me == null:
		await get_tree().process_frame
		me = _main.get_node_or_null("1") as Player
	print("[hitch] since launch until the player is in = %d ms" % Time.get_ticks_msec())
	await get_tree().create_timer(SETTLE).timeout
	print("[hitch] entering the game = %.1f ms" % (_worst / 1000.0))
	print("[hitch] first seconds drawn after = %d ms" % Time.get_ticks_msec())
	var steps := _steps()
	for title: String in steps:
		await _measure(title, steps[title] as Callable)
	await _measure_rate()
	print("[hitch] done")
	get_tree().quit()


func _measure(title: String, step: Callable) -> void:
	var sorted := _recent.duplicate()
	sorted.sort()
	var usual: int = sorted[sorted.size() >> 1]
	await get_tree().process_frame
	_worst = 0
	var programs := WarmUp.programs_made()
	step.call()
	await get_tree().create_timer(WATCH).timeout
	var fresh := WarmUp.programs_made() - programs
	var late := ", %d programs were not ready" % fresh if fresh else ""
	print("[hitch] %s = %.1f ms (usually %.1f ms%s)" % [title, _worst / 1000.0, usual / 1000.0, late])


# The frame rate with everything the steps left standing still in view.
func _measure_rate() -> void:
	var from := Time.get_ticks_usec()
	var frames := 0
	while Time.get_ticks_usec() - from < 3 * FAR:
		await get_tree().process_frame
		frames += 1
	print("[hitch] frame rate = %d" % roundi(frames * float(FAR) / (Time.get_ticks_usec() - from)))


func _steps() -> Dictionary[String, Callable]:
	var spawn := SeedLayout.team_spawn_cell(0)
	var at := func(x: int, y: int, z: int) -> Vector3: return spawn + Vector3(x, y, z)
	var world := BuildWorld.of(get_tree())
	var state := MatchState.of(get_tree())
	var mint: Vector3 = SeedLayout.mint_cells()[0]
	var steps: Dictionary[String, Callable] = {
		"build tool out": me.held_items.equip.bind(HeldItems.BUILD),
		"floor built": func() -> void: me.spawn_floor(at.call(1, 0, 0) as Vector3),
		"ramp built": func() -> void: me.spawn_ramp(at.call(3, 1, 1) as Vector3, Vector3.RIGHT),
		"more floors": _build_floors.bind(at),
		"floor damaged": func() -> void: me.damage_piece(at.call(2, 0, 1) as Vector3),
		"floor broken": func() -> void: me.delete_piece(at.call(2, 0, 1) as Vector3),
		"ramp broken": func() -> void: me.delete_piece(at.call(3, 1, 1) as Vector3),
	}
	for kind in TeleportPiece.KINDS:
		steps["%s in the hand" % kind] = _hold_teleport.bind(kind)
	steps.merge(
		{
			"cross placed": _place.bind(1, "cross", 1, at.call(2, 0, 0)),
			"cross connected": _place.bind(2, "cross", 1, at.call(4, 0, 2)),
			"ortho placed": _place.bind(3, "ortho", 1, at.call(3, 0, 0)),
			"zone placed": _place.bind(4, "zone", 1, at.call(4, 0, -1)),
			"enemy zone placed": _place.bind(5, "zone", ENEMY, at.call(5, 0, 0)),
			"teleported":
			func() -> void: TeleportWorld.of(get_tree()).hopped.emit(TeleportWorld.of(get_tree()).live[0]),
			"teleporter picked up": func() -> void: me.lift_teleport(at.call(4, 0, -1) as Vector3),
			"smoke in the hand": me.held_items.equip.bind(HeldItems.SMOKE),
			"smoke thrown": me.spawn_thrown_smoke.bind(at.call(1, 1, 0), Vector3(1.5, 1, 0)),
			"smoke cloud": me.drop_smoke.bind(at.call(4, 0, 0)),
			"impulse in the hand": me.held_items.equip.bind(HeldItems.IMPULSE),
			"impulse thrown": me.spawn_thrown_impulse.bind(at.call(1, 1, 0), Vector3(1.5, 1, 0)),
			"impulse blast": func() -> void: me.impulse_blast(at.call(3, 0, 0) as Vector3),
			"bat in the hand": me.held_items.equip.bind(HeldItems.BAT),
			"light swing": me.player_input._swing.bind(false),
			"heavy swing": me.player_input._swing.bind(true),
			"other player": _add_enemy.bind(at.call(3, 0, 0)),
			"player hit": _hit_enemy,
			"bat thrown": me.spawn_thrown_bat.bind(at.call(1, 1, 0), Vector3(4, 1, 0)),
			"hit by a light swing": _get_hit.bind(false),
			"hit by a heavy swing": _get_hit.bind(true),
			"flag carried": state.set_flag.bind(0, MatchState.Flag.CARRIED, ENEMY, at.call(3, 0, 0), 0.0),
			"flag dropped": state.set_flag.bind(0, MatchState.Flag.DROPPED, 0, at.call(3, 0, 1), 9.0),
			"mint taken": state.set_mint.bind(mint, 0),
			"mint paid": func() -> void: state.mint_paid.emit(mint),
			"shop opened": me.player_hud.shop.open,
			"shop closed": me.player_hud.shop.close,
			"knockout": func() -> void: me.player_hud.combat_watcher.opponent_down.emit(_enemy(), false, true),
			"died": func() -> void: me.respawn_countdown(1.0),
			"won": func() -> void: me.set_points(MatchRules.CAPTURES_TO_WIN),
			"pause menu": func() -> void: PauseMenu.of(get_tree()).open(),
		}
	)
	assert(world != null)
	return steps


func _build_floors(at: Callable) -> void:
	for x in range(2, 6):
		for z in range(-1, 3):
			me.spawn_floor(at.call(x, 0, z) as Vector3)


func _hold_teleport(kind: String) -> void:
	var one: Dictionary[String, int] = {"cross": 2, "ortho": 2, "zone": 2}
	me.held_items.set_teleports(one, one)
	me.held_items.equip(kind)


func _place(id: int, kind: String, builder: int, cell: Vector3) -> void:
	me.place_teleport([id, kind, builder, cell])


func _enemy() -> Player:
	return _main.get_node_or_null(str(ENEMY)) as Player


func _add_enemy(cell: Vector3) -> void:
	_main.call("add_player_character", ENEMY)
	_enemy().sync_position = cell + Vector3.UP * 0.4
	_enemy().global_position = cell + Vector3.UP * 0.4


func _hit_enemy() -> void:
	me.play_hit_effects(_enemy().global_position)
	me.player_input.last_attack_ms = Time.get_ticks_msec()
	_enemy().set_health(60.0)


func _get_hit(heavy: bool) -> void:
	me.set_stunned(0.5, heavy)
	me.receive_knockback_rpc(Vector3(-0.5, 0.5, 0))
	me.set_health(70.0 if heavy else 85.0)
	me.play_hit_effects(me.global_position)
