class_name AiTests
extends RefCounted

## The trained AI's parts: the network maths (AiBrain), what it sees
## (AiSenses: input size, each side's view, sight blocked by builds) and its
## controls (AiActions pressing the real keys). Run by tests/test_runner.gd.
## The test player "1" (the host side) stands on floor (0, -1, 0).

const TESTS: Array[String] = [
	"test_ai_brain_matches_hand_maths",
	"test_ai_brain_rejects_wrong_shape",
	"test_ai_senses_both_sides_see_the_same_race",
	"test_ai_senses_input_size",
	"test_ai_sight_is_blocked_by_builds",
	"test_ai_actions_press_real_keys",
	"test_ai_edge_check",
	"test_ai_look_check",
	"test_world_shuffle_keeps_spawns_and_footing",
]

const STAND_Y := -0.6

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func _opponent(pos: Vector3) -> Player:
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	other.set_physics_process(false)
	other.global_position = pos
	return other


func test_ai_brain_matches_hand_maths() -> bool:
	var brain := AiBrain.new()
	# 2 inputs -> 1 hidden -> 1 output: h = tanh(0.5 a - b + 0.1), out = tanh(2 h - 0.2)
	var ok := brain.setup({"layers": [2, 1, 1], "weights": [0.5, -1.0, 0.1, 2.0, -0.2]})
	t.check(ok, "a 2-1-1 genome loads")
	var out := brain.think(PackedFloat32Array([1.0, 0.25]))
	var expected := tanh(2.0 * tanh(0.5 - 0.25 + 0.1) - 0.2)
	t.check(absf(out[0] - expected) < 1e-5, "the output is the hand-worked value (%f vs %f)" % [out[0], expected])
	return true


func test_ai_brain_rejects_wrong_shape() -> bool:
	var brain := AiBrain.new()
	t.check(not brain.setup({"layers": [2, 1, 1], "weights": [0.5]}), "too few weights are refused")
	t.check(not brain.setup({"layers": [2, 1]}), "a genome without three layers is refused")
	return true


# Each player's own spawn is x = 0 of its side and the floor it must reach is
# the far end, so one genome can play either end of the line.
func test_ai_senses_both_sides_see_the_same_race() -> bool:
	var last := SeedLayout.LINE_LENGTH - 1
	for peer: int in [SeedLayout.HOST_PEER, 2]:
		var senses := AiSenses.new(peer == SeedLayout.HOST_PEER)
		var own := senses.to_side(SeedLayout.spawn_cell(peer))
		var goal := senses.to_side(SeedLayout.opponent_spawn_cell(peer))
		t.check(own.x == 0.0 and goal.x == float(last), "peer %d: spawn at 0, goal at %d (side view)" % [peer, last])
		var facing := senses.dir_to_side(Vector3.FORWARD.rotated(Vector3.UP, SeedLayout.spawn_yaw(peer)))
		t.check(facing.x > 0.99, "peer %d: spawning facing the goal reads as facing +x" % peer)
		var cell := Vector3(3, 1, -2)
		t.check(senses.to_side(senses.to_side(cell)) == cell, "peer %d: side view turns back exactly" % peer)
	return true


func test_ai_senses_input_size() -> bool:
	BuildWorld.of(t.root.get_tree()).apply_snapshot(SeedLayout.pieces())  # nothing in the way
	var other := _opponent(Vector3(3, STAND_Y, 0))
	var senses := AiSenses.new(true)
	var x := senses.observe(t.player, other, 0.1)
	t.check(x.size() == AiSenses.INPUT_SIZE, "observe gives INPUT_SIZE numbers (%d)" % x.size())
	t.check(x[AiSenses.SELF_SIZE] == 1.0, "an opponent in plain view is marked visible")
	return true


func test_ai_sight_is_blocked_by_builds() -> bool:
	var world := BuildWorld.of(t.root.get_tree())
	world.apply_snapshot({Vector3(0, -1, 0): PlacementRules.FLOOR})
	var other := _opponent(Vector3(0, STAND_Y, -4))
	await t.physics_frame
	t.check(AiSenses.can_see(t.player, other), "nothing between: the AI sees the opponent")
	for y: int in [-1, 0, 1]:  # a wall of ramps across the line of sight
		world.add_piece(Vector3(0, y, -2), BuildWorld.ramp_type(Vector3(0, 0, 1)))
	for i in 2:
		await t.physics_frame
	t.check(not AiSenses.can_see(t.player, other), "a build in between hides the opponent")
	return true


func test_ai_actions_press_real_keys() -> bool:
	var actions := AiActions.new(t.player)
	var out := PackedFloat32Array()
	out.resize(AiActions.OUTPUT_SIZE)
	out[AiActions.Out.FORWARD] = 1.0
	out[AiActions.Out.TURN] = 0.5
	var yaw := t.player.rotation.y
	actions.apply(out)
	for i in 2:
		await t.process_frame  # input events are buffered until the next frame
	t.check(Input.is_key_pressed(KEY_W), "a forward output holds W")
	t.check(not Input.is_key_pressed(KEY_S), "and not S")
	t.check(absf(t.player.rotation.y - yaw - 0.5 * AiActions.MAX_TURN) < 1e-4, "a turn output turns the player")
	actions.release_all()
	for i in 2:
		await t.process_frame
	t.check(not Input.is_key_pressed(KEY_W), "release_all lets go of W")
	return true


func _stand_on_line(pos: Vector3) -> void:
	BuildWorld.of(t.root.get_tree()).apply_snapshot(SeedLayout.pieces())
	t.player.global_position = pos
	t.player.velocity = Vector3.ZERO
	for i in 30:
		await t.physics_frame


func test_ai_edge_check() -> bool:
	await _stand_on_line(Vector3(5, STAND_Y, 0))
	t.check(t.player.is_on_floor(), "the player stands on the line")
	t.check(not AiShaping.near_edge(t.player), "the middle of the 1 m line is not near the edge")
	await _stand_on_line(Vector3(5, STAND_Y, 0.25))
	t.check(AiShaping.near_edge(t.player), "0.05 m from the side edge counts as near it")
	return true


func test_ai_look_check() -> bool:
	await _stand_on_line(Vector3(5, STAND_Y, 0))
	var other := _opponent(Vector3(8, STAND_Y, 0))
	t.player.rotation.y = SeedLayout.spawn_yaw(SeedLayout.HOST_PEER)  # faces +x, toward the opponent
	t.player.camera.rotation.x = 0.0
	await t.physics_frame
	t.check(AiShaping.looking_at(t.player, other), "facing the opponent counts as looking at them")
	t.player.rotation.y += PI / 2
	await t.physics_frame
	t.check(not AiShaping.looking_at(t.player, other), "facing sideways does not")
	return true


# Training's random arena change: never a spawn floor or the floor under a
# player, and the added piece always attaches by the normal rules.
func test_world_shuffle_keeps_spawns_and_footing() -> bool:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var standing := Vector3(5, STAND_Y, 0)
	var players: Array[Vector3] = [standing]
	var ok_remove := true
	var ok_add := true
	var added := 0
	for i in 200:
		var registry := SeedLayout.pieces()
		var change := WorldShuffle.pick(registry, players, rng)
		var gone: Variant = change["remove"]
		if gone != null and (SeedLayout.is_spawn_cell(gone) or gone == Vector3(5, -1, 0)):
			ok_remove = false
		var spot: Variant = change["add"]
		if spot != null:
			added += 1
			if gone != null:
				registry.erase(gone)
			var data := String(change["type"]).split(":")
			var dir := PlacementRules.parse_dir(data[1]) if data.size() > 1 else Vector3.ZERO
			ok_add = ok_add and PlacementRules.is_allowed(data[0], spot, dir, registry)
	t.check(ok_remove, "never removes a spawn floor or the floor a player stands on")
	t.check(ok_add and added > 150, "adds a connected piece nearly every time (%d of 200)" % added)
	return true
