class_name CostTest
extends Node

## Dev only (tools/cost_test.ps1, main.gd's --hitch-test with --cost-test): what a frame
## costs, and what each part of the picture adds to it. Hosts a game alone, builds a small
## arena, then takes one thing away at a time and puts it back:
##   [cost] NAME: frame F ms, card W + H ms (world + hand), processor P ms, drawn N in D calls
## The difference to "everything" is what the thing costs. The card's own clocks are used,
## so other programs on the PC disturb it less, but close them anyway.

const SETTLE_FRAMES := 40
const FRAMES := 300
const LOOK := Vector2(-90.0, -20.0)

var me: Player
var _main: Node
var _world: RID
var _hand: SubViewport
var _restore: Array[Callable] = []


static func start(main: Node) -> void:
	var test := CostTest.new()
	test.name = "CostTest"
	test._main = main
	main.add_child(test)
	test._run()


func _process(_delta: float) -> void:
	if me:
		me.rotation.y = deg_to_rad(LOOK.x)
		me.camera.rotation.x = deg_to_rad(LOOK.y)


## For MatchBench: takes these parts away for good.
func take_from(main: Node, player: Player, titles: PackedStringArray) -> void:
	_main = main
	me = player
	_hand = me.get_node("HUD/SubViewportContainer/SubViewport") as SubViewport
	main.add_child(self)
	set_process(false)
	var parts := _parts()
	for title in titles:
		parts[title].call()


func _run() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	while me == null:
		await get_tree().process_frame
		me = _main.get_node_or_null("1") as Player
	var guard := _main.get_node_or_null("GraphicsGuard")
	if guard:
		guard.set_process(false)  # it must not change the level in between
	_world = get_window().get_viewport_rid()
	_hand = me.get_node("HUD/SubViewportContainer/SubViewport") as SubViewport
	for rid: RID in [_world, _hand.get_viewport_rid()]:
		RenderingServer.viewport_set_measure_render_time(rid, true)
	_build()
	await get_tree().create_timer(4.0).timeout
	print("[cost] window %s, hand %s" % [get_window().size, _hand.size])
	await _measure("everything")
	if "--cost-parts" in OS.get_cmdline_user_args():
		var parts := _parts()
		for title: String in parts:
			parts[title].call()
			await _measure("without " + title)
			for undo in _restore:
				undo.call()
			_restore.clear()
		await _measure("everything again")
	print("[cost] done")
	get_tree().quit()


func _build() -> void:
	if "--cost-match" in OS.get_cmdline_user_args():
		MatchBench.build_board(me)
		return
	var spawn := SeedLayout.team_spawn_cell(0)
	for x in range(1, 7):
		for z in range(-1, 3):
			me.spawn_floor(spawn + Vector3(x, 0, z))
	me.spawn_ramp(spawn + Vector3(7, 1, 0), Vector3.RIGHT)
	me.place_teleport([1, "cross", 1, spawn + Vector3(2, 0, 0)])
	me.place_teleport([2, "cross", 1, spawn + Vector3(4, 0, 2)])


func _measure(title: String) -> void:
	for i in SETTLE_FRAMES:
		await get_tree().process_frame
	var all: Array[Array] = [[], [], [], []]
	var hand := _hand.get_viewport_rid()
	var last := Time.get_ticks_usec()
	for i in FRAMES:
		await get_tree().process_frame
		var now := Time.get_ticks_usec()
		all[0].append((now - last) / 1000.0)
		last = now
		all[1].append(RenderingServer.viewport_get_measured_render_time_gpu(_world))
		all[2].append(RenderingServer.viewport_get_measured_render_time_gpu(hand))
		var drawing := RenderingServer.get_frame_setup_time_cpu()
		drawing += RenderingServer.viewport_get_measured_render_time_cpu(_world)
		all[3].append(drawing + RenderingServer.viewport_get_measured_render_time_cpu(hand))
	var mid: Array[float] = []
	for times in all:
		times.sort()
		mid.append(times[times.size() >> 1] as float)
	var calls := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)
	var drawn := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)
	var line := "[cost] %s: frame %.2f ms, card %.2f + %.2f ms, processor %.2f ms, %d calls, %dk"
	print(line % [title, mid[0], mid[1], mid[2], mid[3], calls, drawn / 1000])


# Sets `property` of `of` until the next measurement is over.
func _swap(of: Object, property: StringName, value: Variant) -> void:
	if of == null or not property in of:
		return
	_restore.append(of.set.bind(property, of.get(property)))
	of.set(property, value)


func _hide_like(pattern: String) -> void:
	for node in _main.get_node("Landscape").find_children(pattern, "GeometryInstance3D", true, false):
		_swap(node, &"visible", false)


func _no_shadow_of(pattern: String) -> void:
	for node in _main.get_node("Landscape").find_children(pattern, "GeometryInstance3D", true, false):
		_swap(node, &"cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


func _parts() -> Dictionary[String, Callable]:
	var window := get_window()
	var look := (_main.get_node("WorldEnvironment") as WorldEnvironment).environment
	var hand_look := Graphics.hand_environment()
	var sun := _main.get_node("Sun")
	return {
		"hand's msaa": _swap.bind(_hand, &"msaa_3d", Viewport.MSAA_DISABLED),
		"hand's colour adjustment": _swap.bind(hand_look, &"adjustment_enabled", false),
		"hand's fog": _swap.bind(hand_look, &"fog_enabled", false),
		"land's shadow": _no_shadow_of.bind("Land"),
		"trees' shadows": _no_shadow_of.bind("Tree*"),
		"shadow samples": _cheap_shadows,
		"clay's finger prints": _plain_clay,
		"sky picture": _swap.bind(look, &"background_mode", Environment.BG_COLOR),
		"ssao's quality": _cheap_ssao,
		"smaa": _swap.bind(window, &"screen_space_aa", Viewport.SCREEN_SPACE_AA_DISABLED),
		"half msaa": _swap.bind(window, &"msaa_3d", Viewport.MSAA_2X),
		"msaa": _swap.bind(window, &"msaa_3d", Viewport.MSAA_DISABLED),
		"ssao": _swap.bind(look, &"ssao_enabled", false),
		"small shadow maps": _small_shadows,
		"glow": _swap.bind(look, &"glow_enabled", false),
		"colour adjustment": _swap.bind(look, &"adjustment_enabled", false),
		"fog": _swap.bind(look, &"fog_enabled", false),
		"sun size": _swap.bind(sun, &"light_angular_distance", 0.0),
		"shadow blending": _swap.bind(sun, &"directional_shadow_blend_splits", false),
		"two of four shadow maps":
		_swap.bind(sun, &"directional_shadow_mode", DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS),
		"shadows": _swap.bind(sun, &"shadow_enabled", false),
		"fill light": _swap.bind(_main.get_node_or_null("Fill"), &"visible", false),
		"clouds": _swap.bind(_main.get_node_or_null("Clouds"), &"visible", false),
		"water": _hide_like.bind("Water"),
		"land": _hide_like.bind("Land"),
		"trees": _hide_like.bind("Tree*"),
		"bushes": _hide_like.bind("Bush*"),
		"rocks": _hide_like.bind("Rock*"),
		"grass": _hide_like.bind("Grass*"),
		"all scenery": _hide_like.bind("*"),
		"hand": _swap.bind(_hand, &"render_target_update_mode", SubViewport.UPDATE_DISABLED),
		"hud": _swap.bind(me.hud, &"visible", false),
	}


func _cheap_shadows() -> void:
	var full := RenderingServer.SHADOW_QUALITY_SOFT_LOW
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	_restore.append(RenderingServer.directional_soft_shadow_filter_set_quality.bind(full))


func _small_shadows() -> void:
	RenderingServer.directional_shadow_atlas_set_size(2048, false)
	_restore.append(RenderingServer.directional_shadow_atlas_set_size.bind(4096, true))


func _cheap_ssao() -> void:
	RenderingServer.environment_set_ssao_quality(RenderingServer.ENV_SSAO_QUALITY_LOW, true, 0.5, 2, 50.0, 300.0)
	_restore.append(
		RenderingServer.environment_set_ssao_quality.bind(
			RenderingServer.ENV_SSAO_QUALITY_MEDIUM, true, 0.5, 2, 50.0, 300.0
		)
	)


func _plain_clay() -> void:
	for path: String in ["res://models/clay_tile.tres", "res://models/clay_print.tres"]:
		var clay := load(path) as StandardMaterial3D
		_swap(clay, &"normal_enabled", false)
		_swap(clay, &"albedo_texture", null)
