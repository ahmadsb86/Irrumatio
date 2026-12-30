class_name MatchBench
extends Node

## Dev only (tools/match_bench.ps1, main.gd's --hitch-test with --match-bench): how fast the
## game runs in the middle of a match. Hosts alone on a board two players have built for
## minutes: about 270 pieces on four levels, teleporters with beams, held mints. Then the
## player runs laps over it with the real keys while an opponent runs, swings and carries the
## flag in front, pieces are built and broken, and smokes, grenades and hits go off, all at
## the same moments in every run. Prints:
##   [bench] frame rate = AVERAGE (1% low LOW), frame MEDIAN ms, 99th P ms
##   [bench] card W + H ms (world + hand), drawing D ms, scripts S ms, physics P ms ...
## --bench-look=FOLDER saves pictures of a few fixed views instead, to compare the look of
## two versions, --bench-level=N plays at Graphics.Level N, and --bench-without=A,B leaves out
## parts of the picture (their names are in tests/cost_test.gd).
## --bench-quiet=A,B leaves out things that happen: build, smoke, blast, swing, hit, enemy (its
## body), me (the player's body and rules), physics (the engine's own step), hud, sound.
## It calls what the server would broadcast, on this machine only; it adds no RPCs.

const SETTLE := 6.0
const SECONDS := 24.0
## After the frame rate, this long is spent asking the card for its times. Not together:
## asking makes the processor wait for the card's thread.
const CARD_SECONDS := 8.0
const ENEMY := 2
const Y := -1.0
const FAR_FIRST := 100000
## The player's lap, and how sharply it looks about on the way.
const LAP: Array[Vector2] = [Vector2(20, -2), Vector2(20, 2), Vector2(3, 2), Vector2(3, -2)]
const NEAR := 0.7
const TURN_SPEED := 5.0
const LOOK_WIDE := 0.45
## Seconds between two of the same thing happening.
const BUILD_EVERY := 0.2
const SMOKE_EVERY := 6.0
const BLAST_EVERY := 4.0
const SWING_EVERY := 0.9
const HIT_EVERY := 2.5
## Where the camera stands for the pictures: x, y, z, yaw, pitch.
const VIEWS: Array[Array] = [
	[1.5, 0.3, 0.0, -90.0, -10.0],
	[12.0, 0.3, 2.0, 120.0, -5.0],
	[4.0, 3.5, 7.0, -50.0, -30.0],
	[22.0, 1.5, -3.0, 70.0, -15.0],
	[11.0, 0.3, 0.0, -20.0, 25.0],
]

var me: Player
var _main: Node
var _running := false
## The frame rate is being taken.
var _timing := false
var _clock := 0.0
var _next: Dictionary[String, float] = {}
var _corner := 0
var _yaw := -PI * 0.5
var _step := 0
var _last := 0
var _frames: PackedFloat32Array = []
var _sums: Dictionary[String, PackedFloat32Array] = {}
var _shaded: Array[RID] = []
## When (usec) the last stage of the frame ended; the processor's time is split by these.
var _stage := 0
## From one frame handed to the drawing thread to the next (seconds). The engine hands one over
## when the one before is drawn, so this is how evenly the picture comes; _frames also has the
## physics steps moving the scripts' clock back and forth.
var _handed: PackedFloat32Array = []
var _handed_at := 0
## Each timed frame's stages, to tell what the slow ones spend their time on.
var _stages: Dictionary[String, float] = {}
var _records: Array[Dictionary] = []
var _ticks := 0
var _quiet: PackedStringArray = []
var _programs := 0
## When a program had to be made during the match, and how many.
var _late: PackedStringArray = []
## --bench-shots=FOLDER: a picture every fifth of a second of the lap.
var _shots := ""
var _next_shot := INF


static func start(main: Node) -> void:
	var test := MatchBench.new()
	test.name = "MatchBench"
	test._main = main
	main.add_child(test)
	test._run()


static func _flag(prefix: String) -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with(prefix):
			return arg.trim_prefix(prefix)
	return ""


## The level to play at, or -1. Settings asks at launch, because the loading screen makes the
## graphics card's programs for the level there is then.
static func asked_level() -> int:
	var level := _flag("--bench-level=")
	return level.to_int() if level else -1


func _run() -> void:
	seed(7)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	while me == null:
		await get_tree().process_frame
		me = _main.get_node_or_null("1") as Player
	var guard := _main.get_node_or_null("GraphicsGuard")
	if guard:
		guard.set_process(false)  # it must not change the level in between
	build_board(me)
	_add_enemy()
	var without := _flag("--bench-without=")
	if without:
		var parts := CostTest.new()
		parts.take_from(_main, me, without.split(","))
	_silence(_flag("--bench-quiet=").split(",", false))
	_shots = _flag("--bench-shots=")
	if _shots:
		_next_shot = 0.0
	var folder := _flag("--bench-look=")
	if folder:
		await _take_pictures(folder)
		get_tree().quit()
		return
	me.global_position = Vector3(4, Y + 0.5, -2)
	me.movement.keys.scripted = true
	_running = true
	await get_tree().create_timer(SETTLE).timeout
	_shaded = [
		get_window().get_viewport_rid(),
		(me.get_node("HUD/SubViewportContainer/SubViewport") as SubViewport).get_viewport_rid()
	]
	for rid in _shaded:
		RenderingServer.viewport_set_measure_render_time(rid, false)
	_watch_stages()
	_frames.clear()
	_sums.clear()
	_records.clear()
	_timing = true
	_last = 0
	await get_tree().create_timer(SECONDS).timeout
	_timing = false
	for rid in _shaded:
		RenderingServer.viewport_set_measure_render_time(rid, true)
	await get_tree().create_timer(CARD_SECONDS).timeout
	_running = false
	_report()
	get_tree().quit()


func _silence(things: PackedStringArray) -> void:
	_quiet = things
	if "enemy" in things:
		_enemy().visible = false
		_enemy().process_mode = Node.PROCESS_MODE_DISABLED
	if "me" in things:
		me.set_physics_process(false)
	if "hud" in things:
		me.set_process(false)
	if "physics" in things:
		PhysicsServer3D.set_active(false)
	if "sound" in things:
		get_node("/root/GameSound").process_mode = Node.PROCESS_MODE_DISABLED


## A board as it stands after minutes of play. Also what tests/cost_test.gd measures with
## --cost-match.
static func build_board(player: Player) -> void:
	var builds: Array[Vector3] = []
	for x in range(1, 23):
		for z in range(-3, 4):
			builds.append(Vector3(x, Y, z))
	for level in range(1, 4):
		for x in range(3, 21):
			for side: int in [-1, 1]:
				if (x + level * 2) % 5 < 3:
					builds.append(Vector3(x, Y + level, side * (3 + level)))
	for cell in builds:
		player.spawn_floor(cell)
	for level in range(1, 4):
		for x: int in [4, 9, 14, 19]:
			player.spawn_ramp(Vector3(x, Y + level, 2 + level), Vector3.BACK)
			player.spawn_ramp(Vector3(x, Y + level, -2 - level), Vector3.FORWARD)
	for cell: Vector3 in [Vector3(6, Y, 3), Vector3(16, Y, -3), Vector3(12, Y, 3)]:
		player.damage_piece(cell)
	var id := 0
	var spots: Array[Vector3i] = [
		Vector3i(5, 0, 0), Vector3i(8, 0, 3), Vector3i(11, 0, 0), Vector3i(8, 0, -3), Vector3i(14, 0, 0)
	]
	for builder: int in [1, ENEMY]:
		for i in spots.size():
			id += 1
			var at := spots[i]
			var cell := Vector3(at.x, Y, at.z) if builder == 1 else Vector3(23 - at.x, Y, -at.z)
			if TeleportWorld.of(player.get_tree()).has_piece(cell):
				continue
			player.place_teleport([id, "cross" if i % 2 else "ortho", builder, cell])
	var state := MatchState.of(player.get_tree())
	var mints := SeedLayout.mint_cells()
	for i in mints.size():
		state.set_mint(mints[i], i % 2)


func _add_enemy() -> void:
	_main.call("add_player_character", ENEMY)
	_move_enemy(0.0)
	var enemy := _enemy()
	enemy.global_position = enemy.sync_position
	enemy.sync_act = BodyMotion.Move.LIGHT
	enemy.sync_item = HeldItems.ORDER.find(HeldItems.BAT) + 1
	var state := MatchState.of(get_tree())
	state.set_flag(0, MatchState.Flag.CARRIED, ENEMY, enemy.sync_position, 0.0)


func _enemy() -> Player:
	return _main.get_node_or_null(str(ENEMY)) as Player


# Runs up and down ahead of the player, always on the board.
func _move_enemy(delta: float) -> void:
	var enemy := _enemy()
	var before := enemy.sync_position
	var x := 12.0 + 7.0 * sin(_clock * 0.55)
	enemy.sync_position = Vector3(x, Y + 0.375, 1.0 * sin(_clock * 0.9))
	if delta > 0.0:
		enemy.sync_velocity = (enemy.sync_position - before) / delta
	enemy.sync_rotation = -PI * 0.5 if enemy.sync_velocity.x > 0.0 else PI * 0.5


func _physics_process(delta: float) -> void:
	if not _running:
		return
	_clock += delta
	_ticks += 1
	_move_enemy(delta)
	var at := Vector2(me.global_position.x, me.global_position.z)
	if at.distance_to(LAP[_corner]) < NEAR:
		_corner = (_corner + 1) % LAP.size()
	var way := LAP[_corner] - at
	_yaw = rotate_toward(_yaw, atan2(-way.x, -way.y), TURN_SPEED * delta)
	me.movement.keys.held_keys = {KEY_W: true}
	if _due("build", BUILD_EVERY):
		_build_or_break()
	if _due("smoke", SMOKE_EVERY):
		me.drop_smoke(Vector3(8 + 7 * (_step % 2), Y, 1))
	if _due("blast", BLAST_EVERY):
		me.impulse_blast(Vector3(11.5, Y, 3))
	if _due("swing", SWING_EVERY):
		me.held_items.equip(HeldItems.BAT)
		me.held_items.motion.play_stab()
		_enemy().sync_act += PlayerAnimation.ACT_BASE
	if _due("hit", HIT_EVERY):
		_enemy().set_health(100.0 if _enemy().health.current < 50.0 else _enemy().health.current - 20.0)
		me.play_hit_effects(_enemy().global_position)


func _due(what: String, every: float) -> bool:
	if what in _quiet or _clock < _next.get(what, every):
		return false
	_next[what] = _clock + every
	return true


# The board's outer row grows and shrinks, so it is about as big at the end.
func _build_or_break() -> void:
	_step += 1
	var cell := Vector3(3 + _step * 5 % 18, Y, 7 if _step % 2 else -7)
	if BuildWorld.of(get_tree()).has_piece(cell):
		me.delete_piece(cell)
	else:
		me.spawn_floor(cell)


func _process(_delta: float) -> void:
	if not _running:
		return
	me.rotation.y = _yaw + LOOK_WIDE * sin(_clock * 1.7)
	me.camera.rotation.x = -0.12 + 0.3 * sin(_clock * 0.8)
	if _clock >= _next_shot:
		_shoot()
	var now := Time.get_ticks_usec()
	if _last > 0 and _timing:
		_frames.append((now - _last) / 1000.0)
		_stages["frame"] = (now - _last) / 1000.0
		_stages["at"] = _clock
		_stages["ticks"] = _ticks
		var made := WarmUp.programs_made()
		if made != _programs:
			_late.append("%.2f:+%d" % [_clock, made - _programs])
		_programs = made
		_records.append(_stages)
		_stages = {}
		_ticks = 0
	_last = now
	if _shaded.is_empty() or _timing:
		return
	_note("card, world", RenderingServer.viewport_get_measured_render_time_gpu(_shaded[0]))
	_note("card, hand", RenderingServer.viewport_get_measured_render_time_gpu(_shaded[1]))
	var drawing := RenderingServer.get_frame_setup_time_cpu()
	for rid in _shaded:
		drawing += RenderingServer.viewport_get_measured_render_time_cpu(rid)
	_note("drawing", drawing)


# What each part of a frame takes on the processor, in the order they come.
func _watch_stages() -> void:
	var first := MatchBenchMark.new()
	first.process_priority = -FAR_FIRST
	first.reached.connect(_end_stage.bind("wait and physics"))
	add_child(first)
	var last := MatchBenchMark.new()
	last.process_priority = FAR_FIRST
	last.reached.connect(_end_stage.bind("scripts"))
	add_child(last)
	RenderingServer.frame_pre_draw.connect(_hand_over)
	RenderingServer.frame_pre_draw.connect(_end_stage.bind("after scripts"))
	RenderingServer.frame_post_draw.connect(_end_stage.bind("draw"))


func _hand_over() -> void:
	var now := Time.get_ticks_usec()
	if _timing and _handed_at > 0:
		_handed.append((now - _handed_at) / 1000000.0)
	_handed_at = now


func _end_stage(what: String) -> void:
	var now := Time.get_ticks_usec()
	if _timing:
		_note(what, (now - _stage) / 1000.0)
		_stages[what] = (now - _stage) / 1000.0
	_stage = now


func _note(what: String, value: float) -> void:
	if not _sums.has(what):
		_sums[what] = PackedFloat32Array()
	_sums[what].append(value)


static func _middle(values: PackedFloat32Array) -> float:
	var sorted := values.duplicate()
	sorted.sort()
	return sorted[sorted.size() >> 1] if sorted.size() else 0.0


func _report() -> void:
	var total := 0.0
	var seconds: PackedFloat32Array = []
	for frame in _frames:
		total += frame
		seconds.append(frame / 1000.0)
	var sorted := _frames.duplicate()
	sorted.sort()
	var count := sorted.size()
	print(
		(
			"[bench] window %s, level %d, %s"
			% [get_window().size, Graphics.level, RenderingServer.get_video_adapter_name()]
		)
	)
	print(
		(
			"[bench] frame rate = %.0f (1%% low %.0f), frame %.3f ms, 99th %.3f ms, worst %.1f ms, %d frames"
			% [
				count * 1000.0 / total,
				DebugHud.low_fps(seconds),
				_middle(_frames),
				sorted[count * 99 / 100],
				sorted[-1],
				count
			]
		)
	)
	var even := _handed.duplicate()
	even.sort()
	print(
		(
			"[bench] picture by picture = 1%% low %.0f, 99th %.3f ms, 99.9th %.3f ms"
			% [
				DebugHud.low_fps(_handed),
				even[even.size() * 99 / 100] * 1000.0,
				even[even.size() * 999 / 1000] * 1000.0
			]
		)
	)
	var parts: Array[String] = []
	for what: String in _sums:
		parts.append("%s %.3f ms" % [what, _middle(_sums[what])])
	print("[bench] " + ", ".join(parts))
	var uneven: Array[String] = []
	for what: String in ["card, world", "card, hand", "drawing"]:
		var values := _sums.get(what, PackedFloat32Array([0.0])) as PackedFloat32Array
		var ordered := values.duplicate()
		ordered.sort()
		uneven.append("%s %.3f ms" % [what, ordered[ordered.size() * 99 / 100]])
	print("[bench] 99th of " + ", ".join(uneven))
	_report_slow()
	# The engine's own clocks hold the longest frame of the last second.
	var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var drawn := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var pieces := BuildWorld.of(get_tree()).registry.size()
	print("[bench] %d pieces, %d calls, %dk triangles" % [pieces, calls, drawn / 1000])


# What frames with and without a physics step spend, and the slowest ones.
func _report_slow() -> void:
	for goal: int in [800, 600, 400]:
		var slower := 0
		for frame in _frames:
			slower += int(frame > 1000.0 / goal)
		print("[bench] frames of at least %d fps: %.1f %%" % [goal, 100.0 - 100.0 * slower / maxi(_frames.size(), 1)])
	print("[bench] programs made late ", " ".join(_late))
	var by_second: Dictionary[int, PackedFloat32Array] = {}
	for record in _records:
		var second := floori(record["at"] as float)
		by_second.get_or_add(second, PackedFloat32Array()).append(record["frame"] as float)
	for second in by_second:
		var times := by_second[second].duplicate()
		times.sort()
		print("[bench] second %d: %.2f ms, 99th %.2f" % [second, _middle(times), times[times.size() * 99 / 100]])
	_records.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return a["frame"] > b["frame"])
	var groups: Dictionary[String, Array] = {
		"with a step": _records.filter(func(r: Dictionary) -> bool: return r["ticks"] > 0),
		"without": _records.filter(func(r: Dictionary) -> bool: return r["ticks"] == 0),
		"slowest 1%": _records.slice(0, _records.size() / 100),
	}
	for title: String in groups:
		var line := "[bench] frames %s (%d):" % [title, groups[title].size()]
		for what: String in ["frame", "wait and physics", "scripts", "after scripts", "draw"]:
			var values: PackedFloat32Array = []
			for record: Dictionary in groups[title]:
				values.append(record.get(what, 0.0) as float)
			line += " %s %.3f," % [what, _middle(values)]
		print(line)
	for record: Dictionary in _records.slice(0, 220):
		print("[bench] slow ", record)


func _take_pictures(folder: String) -> void:
	DirAccess.make_dir_recursive_absolute(folder)
	await get_tree().create_timer(3.0).timeout
	me.set_physics_process(false)
	for smoke: Vector3 in [Vector3(8, Y, 1), Vector3(15, Y, -1)]:
		me.drop_smoke(smoke)
	await get_tree().create_timer(1.5).timeout
	Engine.time_scale = 0.0
	for i in VIEWS.size():
		var view := VIEWS[i]
		for frame in 30:
			me.global_position = Vector3(view[0] as float, view[1] as float, view[2] as float)
			me.rotation.y = deg_to_rad(view[3] as float)
			me.camera.rotation.x = deg_to_rad(view[4] as float)
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_window().get_texture().get_image().save_png(folder.path_join("view%d.png" % i))
	print("[bench] pictures saved")


func _shoot() -> void:
	var at := _next_shot
	_next_shot += 0.2
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(_shots.path_join("%05.1f.jpg" % at))
