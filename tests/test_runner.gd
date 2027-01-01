class_name TestRunner
extends SceneTree

## Headless test runner. Exit code 0 = all passed, 1 = something failed.
##   Summer.exe --headless --path . --script res://tests/test_runner.gd
## (or run tools/verify.ps1, which also does the compile check and lint.)
##
## Tests spawn a real player.tscn named "1". With no network peer set, Godot
## uses an offline peer whose id is 1, so this player is both the server and
## its own client: server-side checks (reach) and client-side rules
## (placement) can both be exercised without a second instance.
## Each test returns true on its last line so a test that dies on a runtime
## error is still counted as failed.

const PLAYER_SCENE := preload("res://player.tscn")
const TESTS: Array[String] = [
	"test_snap_axis",
	"test_seed_layout_spawns_every_piece",
	"test_spawns_are_at_opposite_ends",
	"test_ramp_rotation_round_trip",
	"test_server_rejects_out_of_reach_floor",
	"test_server_accepts_in_reach_floor",
	"test_server_rejects_out_of_reach_deletion",
	"test_ramp_yaw_matches_spawn",
	"test_floor_placement_looking_ahead",
	"test_ramp_placement_looking_down",
	"test_building_in_the_air",
	"test_building_right_after_landing",
	"test_preview_follows_build_tool",
	"test_holding_build_builds_each_new_cell_once",
	"test_held_build_keeps_up_on_the_ground_only",
	"test_slide",
]

var passed := 0
var failed := 0
var player: Player


func _initialize() -> void:
	await process_frame  # root joins the tree on the first frame
	var suites: Dictionary = {}  # test name -> object that runs it
	for t: String in TESTS:
		suites[t] = self
	var sync_tests := BuildSyncTests.new(self)
	for t: String in BuildSyncTests.TESTS:
		suites[t] = sync_tests
	var rules_tests := PlacementRulesTests.new(self)
	for t: String in PlacementRulesTests.TESTS:
		suites[t] = rules_tests
	var combat_tests := CombatTests.new(self)
	for t: String in CombatTests.TESTS:
		suites[t] = combat_tests
	var health_tests := HealthTests.new(self)
	for t: String in HealthTests.TESTS:
		suites[t] = health_tests
	var limit_tests := BuildLimitTests.new(self)
	for t: String in BuildLimitTests.TESTS:
		suites[t] = limit_tests
	var cost_tests := BuildCostTests.new(self)
	for t: String in BuildCostTests.TESTS:
		suites[t] = cost_tests
	var throw_tests := ThrowTests.new(self)
	for t: String in ThrowTests.TESTS:
		suites[t] = throw_tests
	var attack_tests := AttackTests.new(self)
	for t: String in AttackTests.TESTS:
		suites[t] = attack_tests
	var animation_tests := AnimationTests.new(self)
	for t: String in AnimationTests.TESTS:
		suites[t] = animation_tests
	var impulse_tests := ImpulseTests.new(self)
	for t: String in ImpulseTests.TESTS:
		suites[t] = impulse_tests
	var grid_tests := GridBodyTests.new(self)
	for t: String in GridBodyTests.TESTS:
		suites[t] = grid_tests
	var match_tests := MatchTests.new(self)
	for t: String in MatchTests.TESTS:
		suites[t] = match_tests
	var view_tests := MatchViewTests.new(self)
	for t: String in MatchViewTests.TESTS:
		suites[t] = view_tests
	var shop_tests := ShopTests.new(self)
	for t: String in ShopTests.TESTS:
		suites[t] = shop_tests
	var smoke_tests := SmokeTests.new(self)
	for t: String in SmokeTests.TESTS:
		suites[t] = smoke_tests
	var teleport_tests := TeleportTests.new(self)
	for t: String in TeleportTests.TESTS:
		suites[t] = teleport_tests
	var connection_tests := ConnectionTests.new(self)
	for t: String in ConnectionTests.TESTS:
		suites[t] = connection_tests
	var minimap_tests := MinimapTests.new(self)
	for t: String in MinimapTests.TESTS:
		suites[t] = minimap_tests
	var tool_switch_tests := ToolSwitchTests.new(self)
	for t: String in ToolSwitchTests.TESTS:
		suites[t] = tool_switch_tests
	var hud_tests := HudTests.new(self)
	for t: String in HudTests.TESTS:
		suites[t] = hud_tests
	var hint_tests := ToolHintTests.new(self)
	for t: String in ToolHintTests.TESTS:
		suites[t] = hint_tests
	var lighting_tests := LightingTests.new(self)
	for t: String in LightingTests.TESTS:
		suites[t] = lighting_tests
	var sound_tests := SoundTests.new(self)
	for t: String in SoundTests.TESTS:
		suites[t] = sound_tests
	var camera_tests := CameraFeelTests.new(self)
	for t: String in CameraFeelTests.TESTS:
		suites[t] = camera_tests
	var feel_hud_tests := FeelHudTests.new(self)
	for t: String in FeelHudTests.TESTS:
		suites[t] = feel_hud_tests
	var jump_tests := JumpAssistTests.new(self)
	for t: String in JumpAssistTests.TESTS:
		suites[t] = jump_tests
	var buffer_tests := SwingBufferTests.new(self)
	for t: String in SwingBufferTests.TESTS:
		suites[t] = buffer_tests
	var effects_tests := EffectsTests.new(self)
	for t: String in EffectsTests.TESTS:
		suites[t] = effects_tests
	var wall_tests := WallTests.new(self)
	for t: String in WallTests.TESTS:
		suites[t] = wall_tests
	var walk_off_tests := WalkOffTests.new(self)
	for t: String in WalkOffTests.TESTS:
		suites[t] = walk_off_tests
	var same_tests := SameAnswerTests.new(self)
	for t: String in SameAnswerTests.TESTS:
		suites[t] = same_tests
	var keybind_tests := KeybindTests.new(self)
	for t: String in KeybindTests.TESTS:
		suites[t] = keybind_tests
	for t: String in suites:
		await _reset_world()
		var target: Object = suites[t]
		var ok: Variant = await target.call(t)
		if ok != true:
			failed += 1
			push_error("FAIL %s: did not finish (runtime error?)" % t)
	print("Results: %d passed, %d failed" % [passed, failed])
	_clear_world()
	await process_frame
	quit(1 if failed > 0 else 0)


# --- helpers -----------------------------------------------------------------


func check(condition: bool, label: String) -> void:
	if condition:
		passed += 1
	else:
		failed += 1
		push_error("FAIL " + label)


func check_eq(actual: Variant, expected: Variant, label: String) -> void:
	if actual == expected:
		passed += 1
	else:
		failed += 1
		push_error("FAIL %s: expected %s, got %s" % [label, expected, actual])


## Breaks a piece with one request, as a heavy swing does (skipping the
## server's heavy cooldown, so tests can break several in a row).
func break_piece(p: Player, cell: Vector3) -> void:
	p._last_heavy_ms = -1000000
	p.request_deletion.rpc_id(1, cell, true)


func _clear_world() -> void:
	for child: Node in root.get_children():
		child.queue_free()


# Fresh player (named "1") on the fixture arena (TestArena), standing still on floor (0, -1, 0).
func _reset_world() -> void:
	_clear_world()
	await process_frame
	PlayerShopNet.free_items = true  # most tests throw things; the shop has its own
	player = PLAYER_SCENE.instantiate() as Player
	player.name = "1"
	root.add_child(player)
	BuildWorld.of(self).apply_snapshot(TestArena.PIECES)  # the fixture arena most tests aim at
	player.global_position = Vector3(0, -0.6, 0)
	await _physics_frames(60)  # let gravity settle the player onto the floor


func _physics_frames(n: int) -> void:
	for i in n:
		await physics_frame


# Floor / Ramp roots only (a piece scene can have more nodes in the group).
func _count_buildables() -> int:
	var n := 0
	for node: Node in get_nodes_in_group("buildable"):
		if node is Floor or node is Ramp:
			n += 1
	return n


# Build reach (0.9 m) only reaches the next tile from near a tile's edge: stand
# at the front edge of the seed floor (0, -1, -1), so (0, -1, -2) is in reach.
func _stand_at_edge() -> void:
	player.global_position = Vector3(0, -0.6, -1.35)
	await _physics_frames(30)


func _look(pitch: float, yaw: float) -> void:
	player.rotation.y = yaw
	player.camera.rotation.x = pitch
	await _physics_frames(2)
	player.build_ray.force_raycast_update()


# --- tests -------------------------------------------------------------------


func test_snap_axis() -> bool:
	check_eq(BuildController.snap_axis(Vector3(0.9, 5, 0.2)), Vector3(1, 0, 0), "snap +x")
	check_eq(BuildController.snap_axis(Vector3(-0.1, -2, -0.7)), Vector3(0, 0, -1), "snap -z")
	return true


func test_seed_layout_spawns_every_piece() -> bool:
	BuildWorld.of(self).apply_snapshot(SeedLayout.pieces())
	check_eq(player.building_registry.size(), 15, "registry is five flag floors a team and five mints")
	check_eq(_count_buildables(), 15, "one node each")
	check(player.building_registry.has(SeedLayout.spawn_cell(1)), "the host's spawn floor")
	check(player.building_registry.has(SeedLayout.spawn_cell(2)), "the client's spawn floor")
	check(not player.building_registry.has(SeedLayout.line_cell(1)), "no bridge between them")
	return true


func test_ramp_rotation_round_trip() -> bool:
	for dir: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var pos := Vector3(20, 5, 20) + dir * 2
		player.spawn_ramp(pos, dir)
		var ramp: Ramp = null
		for node: Node in get_nodes_in_group("buildable"):
			if node is Ramp and (node as Ramp).global_position.is_equal_approx(pos):
				ramp = node
		check(ramp != null, "ramp spawned for %s" % dir)
		if ramp:
			check_eq(ramp.get_pointing(), dir, "get_pointing() matches spawn dir %s" % dir)
	return true


func test_server_rejects_out_of_reach_floor() -> bool:
	var before := player.building_registry.size()
	player.request_floor.rpc_id(1, player.global_position + Vector3(20, 0, 0))
	check_eq(player.building_registry.size(), before, "far floor request ignored")
	return true


func test_server_accepts_in_reach_floor() -> bool:
	var target := Vector3(0, -1, 2)  # next to the seed floor (0, -1, 1)
	player.request_floor.rpc_id(1, target)
	check(player.is_buildable_at_location(target), "near floor request builds")
	return true


func test_server_rejects_out_of_reach_deletion() -> bool:
	var far_piece: Node3D = null
	for node: Node in get_nodes_in_group("buildable"):
		if (node as Node3D).global_position.distance_to(player.global_position) > Player.SERVER_REACH + 3.0:
			far_piece = node
			break
	check(far_piece != null, "found a far piece")
	if far_piece:
		break_piece(player, BuildWorld.piece_cell(far_piece))
		await process_frame
		check(is_instance_valid(far_piece) and not far_piece.is_queued_for_deletion(), "far deletion ignored")
	return true


func test_ramp_yaw_matches_spawn() -> bool:
	for dir: Vector3 in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var pos := Vector3(30, 5, 30) + dir * 2
		player.spawn_ramp(pos, dir)
		for node: Node in get_nodes_in_group("buildable"):
			if node is Ramp and (node as Ramp).global_position.is_equal_approx(pos):
				var r := (node as Ramp).rotation.y
				check(is_equal_approx(r, PlacementRules.ramp_yaw(dir)), "preview yaw = spawned yaw for %s" % dir)
	return true


# In game: standing on seed floor (0, -1, 0), floor (0, -1, -1) ahead.
func test_floor_placement_looking_ahead() -> bool:
	await _stand_at_edge()
	check(player.movement.on_floor(), "player is on the floor")
	await _look(-0.4, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.FLOOR)
	check_eq(p.get("pos"), Vector3(0, -1, -2), "floor goes past the floor ahead")
	return true


func test_ramp_placement_looking_down() -> bool:
	await _stand_at_edge()
	await _look(-0.5, 0.0)
	var p := player.build_controller.placement_to_build(BuildController.RAMP)
	check_eq(p.get("pos"), Vector3(0, 0, -2), "ramp rises from the floor's edge")
	check_eq(p.get("dir"), PlacementRulesTests.NORTH, "ramp faces the player's direction")
	await _look(-0.5, -PI / 2)  # turn to face east (+X)
	p = player.build_controller.placement_to_build(BuildController.RAMP)
	check_eq(p.get("dir"), Vector3(1, 0, 0), "ramp turns with the player")
	return true


func test_preview_follows_build_tool() -> bool:
	await _stand_at_edge()
	await _look(-0.4, 0.0)
	player.held_items.equip(HeldItems.BAT)
	await _physics_frames(2)
	check_eq(player.build_controller.preview.shown_kind, "", "no preview with the bat")
	player.held_items.equip(HeldItems.BUILD)
	await _physics_frames(2)
	var preview := player.build_controller.preview
	check_eq(preview.shown_kind, "floor", "preview shows the piece in hand")
	check(preview.global_position.is_equal_approx(Vector3(0, -1, -2)), "preview sits where the floor would go")
	player.global_position = Vector3(0, -0.6, 0)
	await _physics_frames(30)
	player.build_controller.last_build = BuildController.RAMP
	await _look(-0.5, 0.0)
	check_eq(preview.shown_kind, "ramp", "preview switches to the ramp")
	check(preview.global_position.is_equal_approx(Vector3(0, 0, -1)), "on the floor aimed at")
	check(preview._line_mat.albedo_color.g < 0.5, "red, since nothing goes on top of a floor")
	var before := _count_buildables()
	player._build_now(BuildController.RAMP)
	check_eq(_count_buildables(), before, "and a press builds nothing")
	await _stand_at_edge()
	await _look(-0.5, 0.0)
	check(preview.global_position.is_equal_approx(Vector3(0, 0, -2)), "at the edge the ramp has room")
	check(preview._line_mat.albedo_color.g > 0.9, "so it is white again")
	return true


# Nobody builds in mid-air (BuildController.BUILD_NEEDS_GROUND; Haiqa, 2027-01-01).
func test_building_in_the_air() -> bool:
	await _stand_at_edge()
	await _look(-0.4, 0.0)
	player.global_position.y += 0.5
	player.velocity = Vector3(0, 2, 0)
	await _physics_frames(2)
	await _look(-0.4, 0.0)
	check(not player.movement.on_floor(), "player is airborne")
	check(player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "no floor can be built mid-air")
	check(player.build_controller.placement_for(BuildController.RAMP).is_empty(), "nor a ramp")
	return true


func test_building_right_after_landing() -> bool:
	await _stand_at_edge()
	await _look(-0.4, 0.0)
	player.build_controller.grounded_time = 0.0  # as if this frame were a bhop landing
	check(player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "nothing on the landing frame")
	await _physics_frames(ceili(BuildController.GROUND_TIME_TO_BUILD * Engine.physics_ticks_per_second) + 2)
	check(not player.build_controller.placement_for(BuildController.FLOOR).is_empty(), "but standing a moment later")
	return true


# A click builds one piece (it may be inferred, ahead of the crosshair).
# Holding the button builds again only once the player moves or turns, the
# preview is on a new cell and the crosshair is on that cell (not inferred).
func test_holding_build_builds_each_new_cell_once() -> bool:
	await _stand_at_edge()
	await _look(-0.15, 0.0)  # nearly level: the crosshair passes over the next tile
	player.held_items.equip(HeldItems.BUILD)
	await _physics_frames(2)
	var before := _count_buildables()
	check_eq(player.build_controller.drag_build_kind(true), "", "nothing builds while no button is held")
	Input.action_press("floor")
	player._build_now(BuildController.FLOOR)  # what the press does in _input
	await _physics_frames(40)
	check(player.is_buildable_at_location(Vector3(0, -1, -2)), "the click builds at the preview")
	check_eq(_count_buildables() - before, 1, "holding still builds exactly one piece")
	check_eq(player.build_controller.preview.shown_kind, "", "and nothing is outlined that won't be built")
	player.global_position.z -= 1.0  # step onto the next floor: the preview moves on
	await _physics_frames(5)
	check_eq(_count_buildables() - before, 1, "no more inferred pieces during the hold")
	await _look(-0.8, 0.0)  # crosshair on the next tile
	await _physics_frames(5)
	check_eq(_count_buildables() - before, 2, "aiming at a tile while held builds it")
	check(player.is_buildable_at_location(Vector3(0, -1, -3)), "the tile under the crosshair, straight ahead")
	await _physics_frames(40)
	check_eq(_count_buildables() - before, 2, "then nothing more until the player moves again")
	Input.action_release("floor")
	await _physics_frames(2)
	return true


# Over the void with the floor button held: walking goes on and on, a hop builds nothing.
func test_held_build_keeps_up_on_the_ground_only() -> bool:
	var m := player.movement
	m.keys.scripted = true
	PlayerShopNet.free_items = false  # each floor is paid for on the way
	for hops: bool in [false, true]:
		player.bricks = 40
		BuildWorld.of(self).apply_snapshot({Vector3(0, -1, 0): "floor"})
		player.velocity = Vector3.ZERO
		player.global_position = Vector3(0, -1.0 + GridBody.FEET_BELOW_ORIGIN, 0)
		m.keys.held_keys = {}
		await _look(-0.5, 0.0)
		await _physics_frames(40)
		player._build_now(BuildController.FLOOR)
		m.keys.held_keys = {KEY_W: true}
		m.keys.held_actions = {&"floor": true}
		if hops:
			m.keys.held_keys[KEY_SPACE] = true
			m.keys.held_actions[&"ui_accept"] = true
		var ticks := 0
		while ticks < 330 and player.global_position.y > -1.0:
			await physics_frame
			ticks += 1
		if hops:
			check(ticks < 330, "hopping runs out of floor (after %d ticks)" % ticks)
			check(_count_buildables() <= 3, "with nothing built in the air (%d floors)" % _count_buildables())
		else:
			check_eq(ticks, 330, "two seconds of walking without a gap")
	m.keys.held_keys = {}
	m.keys.held_actions = {}
	m.keys.scripted = false
	PlayerShopNet.free_items = true
	return true


func test_slide() -> bool:
	var line: Dictionary = {}
	for i in 14:
		line[Vector3(0, -1, -i)] = "floor"
	BuildWorld.of(self).apply_snapshot(line)
	var m := player.movement
	m.keys.scripted = true
	player.rotation.y = 0.0
	m.keys.held_keys = {KEY_W: true, SlideMove.KEY: true}
	await _physics_frames(40)
	check(not m.slide.active, "nothing happens until it is bought")
	player._set_slides_left(2)
	await _physics_frames(2)
	check(not m.slide.active, "nor before the key is pressed anew")
	m.keys.held_keys.erase(SlideMove.KEY)
	await _physics_frames(2)
	m.keys.held_keys[SlideMove.KEY] = true
	await _physics_frames(2)
	check(m.slide.active and m.measured_speed > PlayerMovement.SPEED * 2.0, "the key starts it")
	check_eq(m.slide.left, 1, "and uses one up")
	var from := player.global_position.z
	while m.slide.active:
		await physics_frame
	var gone := from - player.global_position.z
	check(absf(gone - SlideMove.DISTANCE) < 0.3, "it goes its distance (%.2f m)" % gone)
	await _physics_frames(ceili(SlideMove.COOLDOWN * 165.0) + 20)
	check(not m.slide.active, "holding the key doesn't slide again")
	for expected: bool in [true, false]:
		m.keys.held_keys.erase(SlideMove.KEY)
		await _physics_frames(2)
		m.keys.held_keys[SlideMove.KEY] = true
		await _physics_frames(2)
		check_eq(m.slide.active, expected, "a new press slides only while one is left")
		await _physics_frames(ceili((SlideMove.TIME + SlideMove.COOLDOWN) * 165.0) + 20)
	m.keys.held_keys = {}
	return true


func test_spawns_are_at_opposite_ends() -> bool:
	check(SeedLayout.spawn_cell(1) != SeedLayout.spawn_cell(2), "host and client spawn on different floors")
	check_eq(SeedLayout.opponent_spawn_cell(1), SeedLayout.spawn_cell(2), "the host's opponents spawn at the far end")
	check_eq(SeedLayout.opponent_spawn_cell(2), SeedLayout.spawn_cell(1), "and the client's at the host's")
	var apart := SeedLayout.spawn_cell(1).distance_to(SeedLayout.spawn_cell(2))
	check(apart >= SeedLayout.LINE_LENGTH - 1, "line length apart")
	return true
