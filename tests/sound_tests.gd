class_name SoundTests
extends RefCounted

## GameSound: every sound is there and short enough, and the right one is heard for what
## happens, from what this machine knows. Nothing is heard out loud: a headless
## engine has no speakers. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_every_sound_has_its_recordings",
	"test_music_parts_stay_in_step",
	"test_ground_under_the_feet",
	"test_an_opponent_is_heard_walking",
	"test_equal_speeds_sound_equal",
	"test_landing_and_hopping_are_heard",
	"test_an_opponents_moves_are_heard",
	"test_building_and_breaking_are_heard",
	"test_loading_an_arena_is_silent",
	"test_thrown_bats_are_heard",
	"test_flags_say_whose_they_are",
	"test_capture_is_one_piece_of_news",
	"test_mint_news_is_about_my_team",
	"test_hits_sound_like_what_hit",
	"test_pieces_in_the_way_are_counted",
	"test_busy_moments_keep_what_matters",
	"test_music_follows_the_match",
	"test_volumes_are_remembered",
	"test_leaving_a_game_and_coming_back",
]
const OTHER := 2
const TEST_FILE := "user://sound_test.cfg"
const STEP := 1.0 / 60.0

var t: TestRunner
var _sound: GameSound
var _heard: Array[String] = []


func _init(runner: TestRunner) -> void:
	t = runner


# --- helpers -----------------------------------------------------------------


# A running sound system. The test turns its clock, so a slow machine changes nothing.
func _listen() -> void:
	GameSession.launched = true
	_sound = GameSound.new()
	t.root.add_child(_sound)
	_sound.set_process(false)
	_sound.voices.played.connect(func(sound: String) -> void: _heard.append(sound))
	_run(2)
	_heard.clear()


func _run(frames: int) -> void:
	for i in frames:
		_sound._process(STEP)


func _done() -> bool:
	GameSession.launched = false
	SoundSettings.load_all()
	return true


func _add_opponent(at: Vector3) -> Player:
	var other := TestRunner.PLAYER_SCENE.instantiate() as Player
	other.name = str(OTHER)
	t.root.add_child(other)
	_put_body(other, at)
	other.set_physics_process(false)  # moved by hand
	return other


func _put_body(body: Player, at: Vector3) -> void:
	body.global_position = at + Vector3.UP * GridBody.FEET_BELOW_ORIGIN
	body.sync_position = body.global_position


func _count(sound: String) -> int:
	return _heard.count(sound)


# --- tests -------------------------------------------------------------------


func test_every_sound_has_its_recordings() -> bool:
	SoundBank.load_all()
	for sound: String in SoundBank.PLAYED.keys() + SoundBank.STEMS + [SoundBank.WIND]:
		t.check(not SoundBank.all(sound).is_empty(), "there is a recording of " + sound)
	for sound: String in SoundBank.PLAYED:
		if SoundBank.all(sound).size() < 2:
			continue
		var before := SoundBank.pick(sound)
		for i in 10:
			var now := SoundBank.pick(sound)
			t.check(now != before, sound + " never plays the same recording twice in a row")
			before = now
	return true


func test_music_parts_stay_in_step() -> bool:
	SoundBank.load_all()
	var length := (SoundBank.all(SoundBank.STEMS[0])[0] as AudioStream).get_length()
	for stem in SoundBank.STEMS:
		var wav := SoundBank.all(stem)[0] as AudioStreamWAV
		t.check(is_equal_approx(wav.get_length(), length), stem + " is as long as the others")
		t.check_eq(wav.loop_mode, AudioStreamWAV.LOOP_FORWARD, stem + " goes round")
	return true


func test_ground_under_the_feet() -> bool:
	var ramp := BuildWorld.ramp_type(Vector3.RIGHT)
	var registry := {Vector3(0, 0, 0): "floor", Vector3(1, 1, 0): ramp}
	t.check_eq(FootGround.cell_under(Vector3(0, 0.0, 0), registry), Vector3(0, 0, 0), "on a floor")
	t.check_eq(FootGround.cell_under(Vector3(0, 0.3, 0), registry), null, "over a floor")
	t.check_eq(FootGround.cell_under(Vector3(3, 0.0, 0), registry), null, "beside everything")
	t.check_eq(FootGround.cell_under(Vector3(1, 0.7, 0), registry), Vector3(1, 1, 0), "halfway up a ramp")
	var world := BuildWorld.of(t)
	var home := SeedLayout.spawn_cell(1)
	t.check_eq(FootGround.step_sound(home, world, null), FootGround.STONE, "a spawn floor is stone")
	world.apply_snapshot({Vector3(0, 0, 3): "floor", Vector3(1, 1, 3): ramp})
	t.check_eq(FootGround.step_sound(Vector3(0, 0, 3), world, null), FootGround.CLAY, "a built floor is clay")
	t.check_eq(FootGround.step_sound(Vector3(1, 1, 3), world, null), FootGround.RAMP, "a ramp")
	world.mark_damaged(Vector3(0, 0, 3))
	t.check_eq(FootGround.step_sound(Vector3(0, 0, 3), world, null), FootGround.CRACKED, "a cracked floor")
	return true


func test_an_opponent_is_heard_walking() -> bool:
	var line: Dictionary = {}
	for x in range(3, 12):
		line[Vector3(x, -1, 0)] = "floor"
	BuildWorld.of(t).apply_snapshot(line)
	var other := _add_opponent(Vector3(3, -1, 0))
	_listen()
	other.animation.update_remote(STEP)
	other.sync_velocity = Vector3(PlayerMovement.SPEED, 0, 0)
	for i in 60:
		_put_body(other, Vector3(3.0 + i * STEP * PlayerMovement.SPEED, -1, 0))
		other.animation.body._process(STEP)  # its feet tell when they come down
		_run(1)
	other.sync_velocity = Vector3.ZERO
	var steps := _count("step_clay")
	t.check(steps >= 2 and steps <= 4, "a second of running is 2 to 4 steps, got %d" % steps)
	_heard.clear()
	_run(60)
	t.check(_heard.is_empty(), "someone standing still is silent, got %s" % str(_heard))
	other.presence.hide_for(3.0)
	for i in 60:
		_put_body(other, Vector3(3.0 + i * STEP * PlayerMovement.SPEED, -1, 0))
		_run(1)
	t.check(_heard.is_empty(), "someone waiting to respawn is silent, got %s" % str(_heard))
	return _done()


func test_equal_speeds_sound_equal() -> bool:
	var lines: Dictionary = {}
	for x in range(0, 16):
		lines[Vector3(x, -1, 0)] = "floor"
		lines[Vector3(x, -1, 2)] = "floor"
	BuildWorld.of(t).apply_snapshot(lines)
	var other := _add_opponent(Vector3(0, -1, 2))
	_listen()
	other.animation.update_remote(STEP)
	var steps: Array[int] = []
	var sway := t.player.held_items.motion.sway
	for body: Player in [t.player, other]:
		_heard.clear()
		t.player.movement.measured_speed = PlayerMovement.SPEED if body == t.player else 0.0
		body.sync_velocity = Vector3(PlayerMovement.SPEED, 0, 0)
		for i in 300:
			_put_body(body, Vector3(i * STEP * PlayerMovement.SPEED, -1, 2 if body == other else 0))
			other.animation.body._process(STEP)
			sway.tick(STEP)  # my steps are the low points of the hand
			_run(1)
		body.sync_velocity = Vector3.ZERO
		_run(5)
		steps.append(_heard.filter(func(sound: String) -> bool: return sound.begins_with("step_")).size())
	t.check(steps[0] > 10 and absi(steps[0] - steps[1]) <= 1, "as many steps for me as for them, got %s" % str(steps))
	return _done()


func test_landing_and_hopping_are_heard() -> bool:
	BuildWorld.of(t).apply_snapshot({Vector3(3, -1, 0): "floor"})
	var other := _add_opponent(Vector3(3, -1, 0))
	_listen()
	var speed := PlayerMovement.JUMP_VELOCITY
	var height := 0.0
	while height >= 0.0:
		height += speed * STEP
		speed -= PlayerMovement.GRAVITY * STEP
		other.sync_velocity = Vector3(0, speed, 0)
		_put_body(other, Vector3(3, -1.0 + maxf(height, 0.0), 0))
		_run(1)
	other.sync_velocity = Vector3.ZERO
	_run(2)
	t.check_eq(_heard, ["hop", "land"] as Array[String], "a jump is a hop and a landing")
	return _done()


func test_an_opponents_moves_are_heard() -> bool:
	BuildWorld.of(t).apply_snapshot({Vector3(3, -1, 0): "floor"})
	var other := _add_opponent(Vector3(3, -1, 0))
	for title: String in [PlayerSounds.ACTED, PlayerSounds.STEPPED]:
		if not other.animation.has_signal(title):
			other.animation.add_user_signal(title)
	_listen()
	other.animation.emit_signal(PlayerSounds.ACTED, PlayerSounds.DRAW)
	other.animation.emit_signal(PlayerSounds.ACTED, 0)
	other.animation.emit_signal(PlayerSounds.ACTED, PlayerSounds.HEAVY)
	t.check(_count("charge") == 1 and _heard.size() == 2, "a throw drawn back, a swing, got %s" % str(_heard))
	t.check(_heard[-1].begins_with("swing"), "the swing comes last")
	_heard.clear()
	other.animation.emit_signal(PlayerSounds.STEPPED, other.global_position)
	t.check(_heard.is_empty(), "feet shuffling on the spot are silent")
	return _done()


func test_building_and_breaking_are_heard() -> bool:
	_listen()
	var world := BuildWorld.of(t)
	world.add_piece(Vector3(0, 0, 5), "floor", 1)
	world.add_piece(Vector3(1, 1, 5), BuildWorld.ramp_type(Vector3.RIGHT), 1)
	_run(1)
	t.check(_count("build_floor") == 1 and _count("build_ramp") == 1, "a floor and a ramp, got %s" % str(_heard))
	world.mark_damaged(Vector3(0, 0, 5))
	_run(1)
	t.check_eq(_count("crack"), 1, "a cracked piece")
	world.remove_piece(Vector3(0, 0, 5))
	_run(2)
	t.check_eq(_count("break"), 1, "a broken piece")
	return _done()


func test_loading_an_arena_is_silent() -> bool:
	_listen()
	BuildWorld.of(t).apply_snapshot(SeedLayout.pieces())
	_run(3)
	t.check(_heard.is_empty(), "a new arena is not built by anyone, got %s" % str(_heard))
	return _done()


func test_thrown_bats_are_heard() -> bool:
	_listen()
	var opponent := _add_opponent(Vector3(4, -1, 0))
	opponent.spawn_thrown_bat(Vector3(4, 0, 0), Vector3(0, 0, 1))
	await t.process_frame  # it gets its place only after it has come in
	_run(2)
	t.check_eq(_count("throw"), 1, "an opponent's throw")
	t.check_eq(_count("bat_whirl"), 1, "turning in the air")
	opponent.free()
	_run(2)
	t.check(_sound._arena._flying.is_empty(), "a bat gone with its thrower is let go of")
	_heard.clear()
	t.player.spawn_thrown_bat(Vector3(0, 0, 0), Vector3(0, 0, 1))
	await t.process_frame
	(t.player.get_node("ThrownBat") as ThrownBat).rest_at(Vector3(0, -0.9, 3))
	_run(2)
	t.check_eq(_count("bat_land"), 1, "and one that lands is heard landing")
	return _done()


func test_flags_say_whose_they_are() -> bool:
	_listen()
	var state := MatchState.of(t)
	state.match_time = 10.0
	state.set_flag(1, MatchState.Flag.CARRIED, 1, Vector3.ZERO, 0.0)
	state.set_flag(0, MatchState.Flag.CARRIED, OTHER, Vector3.ZERO, 0.0)
	state.set_flag(1, MatchState.Flag.DROPPED, 0, Vector3.ZERO, 15.0)
	state.set_flag(1, MatchState.Flag.HOME, 0, Vector3.ZERO, 0.0)
	_run(20)
	var news: Array[String] = ["flag_taken_ours", "flag_taken_theirs", "flag_dropped", "flag_home"]
	t.check_eq(_heard, news, "flag news in order")
	return _done()


func test_capture_is_one_piece_of_news() -> bool:
	_listen()
	var state := MatchState.of(t)
	state.match_time = 10.0
	state.set_flag(1, MatchState.Flag.CARRIED, 1, Vector3.ZERO, 0.0)
	_run(5)
	_heard.clear()
	state.set_flag(1, MatchState.Flag.HOME, 0, Vector3.ZERO, 0.0)
	_run(2)
	t.player.points = 1
	_run(30)
	t.check_eq(_heard, ["capture_ours"] as Array[String], "a capture, not a flag going home too")
	_heard.clear()
	t.player.points = MatchRules.CAPTURES_TO_WIN
	_run(30)
	t.check_eq(_heard, ["win"] as Array[String], "the last capture is the win")
	return _done()


func test_mint_news_is_about_my_team() -> bool:
	_listen()
	var state := MatchState.of(t)
	state.match_time = 10.0
	var cell := SeedLayout.mint_cells()[0]
	state.set_mint(cell, 1)
	t.check(_heard.is_empty(), "their mint is no news to me")
	state.set_mint(cell, 0)
	state.set_mint(cell, MatchRules.NO_TEAM)
	t.check_eq(_heard, ["mint_taken", "mint_lost"] as Array[String], "my mint, won and lost")
	return _done()


func test_hits_sound_like_what_hit() -> bool:
	t.check_eq(CombatSounds.hit_sound(PlayerHealth.FIST_DAMAGE, true), "hit_fist", "a fist")
	t.check_eq(CombatSounds.hit_sound(PlayerHealth.HIT_DAMAGE, false), "hit_light", "a light swing")
	t.check_eq(CombatSounds.hit_sound(PlayerHealth.HIT_DAMAGE, true), "hit_heavy", "a heavy swing")
	return true


func test_pieces_in_the_way_are_counted() -> bool:
	BuildWorld.of(t).apply_snapshot({Vector3(0, 2, 5): "floor", Vector3(0, 3, 5): "floor"})
	await t.physics_frame
	await t.physics_frame
	var world := t.player.get_world_3d()
	t.check_eq(SoundVoices.walls_between(world, Vector3(0, 0, 5), Vector3(0, 5, 5)), 2, "two floors above")
	t.check_eq(SoundVoices.walls_between(world, Vector3(0, 0, 5), Vector3(0, 1, 5)), 0, "nothing between")
	t.check_eq(
		SoundVoices.walls_between(world, Vector3(1, 3, 5), Vector3(0, 2.1, 5)), 0, "a step isn't behind its floor"
	)
	return true


func test_busy_moments_keep_what_matters() -> bool:
	_listen()
	var voices := _sound.voices
	for i in 30:
		voices.play("step_clay")
	t.check(voices.busy() <= SoundBank.most("step_clay"), "steps don't pile up")
	for sound: String in SoundBank.PLAYED:
		if SoundBank.rank(sound) == SoundBank.Rank.IMPORTANT:
			for i in 3:
				voices.play(sound)
	t.check(voices.busy() <= SoundVoices.FLAT, "no more voices than there are")
	t.check(voices.play("equip") == null, "a detail gives way to what matters")
	t.check(voices.play("win") != null, "what matters is always heard")
	return _done()


func test_music_follows_the_match() -> bool:
	var state := MatchState.of(t)
	t.check_eq(MusicDirector.mood_of(null), MusicDirector.Mood.MENU, "the menu")
	state.match_running = true
	t.check_eq(MusicDirector.mood_of(t.player), MusicDirector.Mood.PLAY, "calm play")
	state.flag_state[1] = MatchState.Flag.CARRIED
	t.check_eq(MusicDirector.mood_of(t.player), MusicDirector.Mood.FLAG, "a flag on the move")
	t.player.movement.respawn_left = 2.0
	t.check_eq(MusicDirector.mood_of(t.player), MusicDirector.Mood.WAITING, "waiting to respawn")
	t.player.movement.respawn_left = 0.0
	state.flag_state[1] = MatchState.Flag.HOME
	t.player.points = MatchRules.CAPTURES_TO_WIN - 1
	t.check_eq(MusicDirector.mood_of(t.player), MusicDirector.Mood.CLOSE, "one capture from winning")
	return true


func test_volumes_are_remembered() -> bool:
	SoundMixer.make_buses()
	SoundSettings.set_volume(SoundSettings.MUSIC, 0.0)
	t.check(AudioServer.is_bus_mute(AudioServer.get_bus_index(SoundMixer.MUSIC)), "0 is silent")
	SoundSettings.set_volume(SoundSettings.MUSIC, 0.35)
	t.check(not AudioServer.is_bus_mute(AudioServer.get_bus_index(SoundMixer.MUSIC)), "more is not")
	SoundSettings.save(TEST_FILE)
	SoundSettings.set_volume(SoundSettings.MUSIC, 1.0)
	SoundSettings.load_all(TEST_FILE)
	t.check(is_equal_approx(SoundSettings.volume(SoundSettings.MUSIC), 0.35), "read back from the file")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(TEST_FILE))
	return _done()


func test_leaving_a_game_and_coming_back() -> bool:
	_listen()
	t.player.free()
	for leftover in GameSession.LEFTOVERS:
		var node := t.root.get_node_or_null(leftover)
		if node:
			node.free()
	_run(5)
	t.check(t.root.get_node_or_null(BuildWorld.NODE_NAME) == null, "the menu makes no arena")
	t.player = TestRunner.PLAYER_SCENE.instantiate() as Player
	t.player.name = "1"
	t.root.add_child(t.player)
	_run(5)
	_heard.clear()
	BuildWorld.of(t).add_piece(Vector3(0, 0, 5), "floor", 1)
	_run(2)
	t.check_eq(_count("build_floor"), 1, "the next game is heard")
	return _done()
