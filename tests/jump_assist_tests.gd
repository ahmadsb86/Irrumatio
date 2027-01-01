class_name JumpAssistTests
extends RefCounted

## JumpAssist: late and early jumps work, and give nothing over pressing in time.
## Each run drives the real PlayerMovement and GridBody tick by tick from scripted
## keys. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_late_jump_is_never_better_than_the_edge_jump",
	"test_late_jump_only_after_walking_off",
	"test_late_jump_needs_open_air_and_a_standing_edge",
	"test_late_jump_counts_for_the_chain_as_at_the_edge",
	"test_five_hops_reach_top_speed_and_a_hit_ends_them",
	"test_early_tap_jumps_like_holding",
	"test_one_tap_is_one_jump",
	"test_held_hops_are_unchanged",
	"test_scripted_players_get_no_help",
	"test_landed_and_jumped_are_told",
]
const DT := 1.0 / 165.0
const FEET := GridBody.FEET_BELOW_ORIGIN
const LATE_TICKS := 8  # whole ticks in COYOTE_TIME
const BUFFER_TICKS := 13  # whole ticks in BUFFER_TIME
## Room (m) for rounding, and for the air building up speed a bit slower than the ground.
const TOLERANCE := 0.0002
const RUN_TICKS := 330
const FORWARD: Array[Key] = [KEY_W]
const STILL: Array[Key] = []

var t: TestRunner
var m: PlayerMovement
var jumps := 0
var landings: Array[float] = []


func _init(runner: TestRunner) -> void:
	t = runner


# --- helpers -----------------------------------------------------------------


# Stands the player at z = `z` on floors z = 0 .. -2, with a gap of `gap` cells and
# then a long wide floor `down` levels lower. Only _tick moves the player from here.
func _set_up(z := 0.0, down := 1, gap := 0) -> void:
	var pieces := {}
	for i in 3:
		pieces[Vector3(0, 0, -i)] = "floor"
	for i in 14:
		for x in range(-2, 3):
			pieces[Vector3(x, -down, -3 - gap - i)] = "floor"
	BuildWorld.of(t).apply_snapshot(pieces)
	t.player.set_physics_process(false)
	m = t.player.movement
	m.keys.scripted = true
	m.bhop_enabled = true
	m.assist = JumpAssist.new()
	m.respawn(Vector3(0, FEET, z), 0.0)
	m.bhop_count = 0
	m.time_on_ground = 0.0
	m.prev_h_speed = 0.0
	_hold(false)
	jumps = 0
	landings.clear()
	if not m.jumped.is_connected(_on_jumped):
		m.jumped.connect(_on_jumped)
		m.landed.connect(_on_landed)


func _on_jumped() -> void:
	jumps += 1


func _on_landed(speed: float) -> void:
	landings.append(speed)


func _hold(space: bool, move := FORWARD) -> void:
	m.keys.held_keys = {}
	for key: Key in move:
		m.keys.held_keys[key] = true
	m.keys.held_actions = {}
	if space:
		m.keys.held_keys[KEY_SPACE] = true
		m.keys.held_actions[&"ui_accept"] = true


func _tick(count := 1) -> void:
	for i in count:
		m.physics_step(DT)
		m.walk_off.hit_off = true  # a run that misses falls on, nothing brings it back up


# Walks until the tick that took the player off the edge has passed.
func _walk_off() -> void:
	_hold(false)
	_tick()
	while m.on_floor():
		_tick()


# The first tick (from the start of a run) that ends in the air when nobody jumps.
func _edge_tick(z: float, down: int, gap: int) -> int:
	_set_up(z, down, gap)
	_tick()
	var ticks := 1
	while m.on_floor():
		_tick()
		ticks += 1
	return ticks


# Walks forward, taps space on tick `press` (counted from 1) and holds `after` from
# the tick after `turn` on. Returns the position after every tick.
func _run(z: float, down: int, gap: int, press: int, turn: int, after: Array[Key]) -> PackedVector3Array:
	_set_up(z, down, gap)
	var path := PackedVector3Array()
	for i in range(1, RUN_TICKS + 1):
		_hold(i == press, FORWARD if i <= turn else after)
		_tick()
		path.append(t.player.global_position)
	return path


static func _highest(path: PackedVector3Array) -> float:
	var best := -INF
	for p: Vector3 in path:
		best = maxf(best, p.y - FEET)
	return best


# Where (metres past the start of the jump's edge) and when a run comes down.
static func _landing(path: PackedVector3Array, from: int, down: int) -> Vector2:
	for i in range(from, path.size()):
		if absf(path[i].y - FEET + down) < 0.0001 and path[i].y <= path[i - 1].y:
			return Vector2(-2.7 - path[i].z, i)
	return Vector2(INF, INF)


# --- late --------------------------------------------------------------------


func test_late_jump_is_never_better_than_the_edge_jump() -> bool:
	for down in 5:
		var gap := 1 if down == 0 else 0
		var worst := Vector2(-INF, -INF)  # how far a late run is ever ahead, or above
		for phase in 6:
			var z := -2.0 - phase * 0.0031
			var edge := _edge_tick(z, down, gap)
			for after: Array in [[KEY_W], [KEY_W, KEY_D], []]:
				var keys: Array[Key] = []
				keys.assign(after)
				for late in range(1, LATE_TICKS + 1):
					var path := _run(z, down, gap, edge + late, edge + late, keys)
					t.check_eq(jumps, 1, "a press %d ticks late jumps" % late)
					# The edge jump, with the same movement keys on every tick.
					var fair := _run(z, down, gap, edge, edge + late, keys)
					var fair_landing := _landing(fair, edge, down)
					var landing := _landing(path, edge + late, down)
					for i in path.size():
						worst.x = maxf(worst.x, maxf(fair[i].z - path[i].z, path[i].x - fair[i].x))
						if i <= fair_landing.y:
							worst.y = maxf(worst.y, path[i].y - fair[i].y)
					t.check(landing.x != INF or down == 0, "both come down on the floor")
					if landing.x != INF:
						t.check(landing.x <= fair_landing.x + TOLERANCE, "lands no further (%d down)" % down)
						t.check(landing.y <= fair_landing.y, "and no later")
						t.check(_highest(path) < _highest(fair), "and lower")
		t.check(worst.x <= TOLERANCE, "%d down: never ahead (%.6f m)" % [down, worst.x])
		t.check(worst.y <= TOLERANCE, "%d down: never above (%.6f m)" % [down, worst.y])
	return true


func test_late_jump_only_after_walking_off() -> bool:
	_set_up()
	_walk_off()
	_tick(LATE_TICKS)
	_hold(true)
	_tick()
	t.check_eq(jumps, 0, "too late is too late")

	_set_up()
	_tick(20)
	_hold(true)
	_tick()
	_hold(false)
	_tick(2)
	_hold(true)
	_tick(3)
	t.check_eq(jumps, 1, "no second jump in the air")

	for impulse: bool in [false, true]:
		_set_up()
		_walk_off()
		m.start_knockback()
		if impulse:
			m.keep_momentum()
		_hold(true)
		_tick(3)
		t.check_eq(jumps, 0, "not after a push in the air (impulse %s)" % impulse)
		_set_up()
		_tick(20)
		t.player.velocity = Vector3(0, 2, -4)
		m.start_knockback()
		if impulse:
			m.keep_momentum()
		_tick(3)
		_hold(true)
		_tick(3)
		t.check_eq(jumps, 0, "not after being pushed off the ground (impulse %s)" % impulse)

	_set_up()
	_walk_off()
	m.respawn(Vector3(0, FEET + 1.0, 0), 0.0)
	_hold(true)
	_tick(3)
	t.check_eq(jumps, 0, "not after a respawn")

	for on_ground: bool in [false, true]:
		_set_up()
		_tick(20)
		if not on_ground:
			_walk_off()
		t.player.global_position = Vector3(0, FEET + 0.6, -1)
		if on_ground:
			_tick()
		_hold(true)
		_tick(3)
		t.check_eq(jumps, 0, "not after a teleport into the air (from the ground %s)" % on_ground)
	return true


func test_late_jump_needs_open_air_and_a_standing_edge() -> bool:
	for blocked: bool in [false, true]:
		_set_up()
		if blocked:
			BuildWorld.of(t).add_piece(Vector3(0, 1, -4), "floor")
		_walk_off()
		_hold(true)
		_tick()
		t.check_eq(jumps, 0 if blocked else 1, "a ceiling the edge jump would hit (%s)" % blocked)
	_set_up()
	_walk_off()
	BuildWorld.of(t).registry.erase(Vector3(0, 0, -2))
	_hold(true)
	_tick()
	t.check_eq(jumps, 0, "a floor broken away is no edge")
	return true


func test_late_jump_counts_for_the_chain_as_at_the_edge() -> bool:
	for quick: bool in [true, false]:
		# Drops onto the last floor near its edge, or far from it, and walks off.
		var z := -2.55 if quick else -2.0
		_drop_near_edge(z)
		var ground_ticks := 0
		while m.on_floor():
			_tick()
			ground_ticks += 1
		var counts: Array[int] = []
		for late: int in [0, 1, LATE_TICKS]:
			_drop_near_edge(z)
			_tick(ground_ticks + late - 1)
			_hold(true)
			_tick()
			t.check_eq(jumps, 1, "jumped")
			counts.append(m.bhop_count)
		t.check_eq(counts[0], 1 if quick else 0, "at the edge (quick %s)" % quick)
		t.check(counts[1] == counts[0] and counts[2] == counts[0], "and just the same after it")
	return true


# 0.5 mph over the 3.6 m/s it was (Haiqa, 2027-01-01).
func test_five_hops_reach_top_speed_and_a_hit_ends_them() -> bool:
	var top := 3.6 + 0.5 / Speedometer.MPH
	_set_up()
	var pieces := {}
	for i in 40:
		pieces[Vector3(0, 0, -i)] = "floor"
	BuildWorld.of(t).apply_snapshot(pieces)
	_hold(true)
	while jumps < 6:  # the first is from a stand, then five hops
		_tick()
	_tick(20)
	t.check_eq(m.bhop_count, 5, "five hops")
	t.check(absf(m.measured_speed - top) < 0.02, "at top speed (%.2f m/s)" % m.measured_speed)
	while jumps < 8:
		_tick()
	_tick(20)
	t.check(absf(m.measured_speed - top) < 0.02, "and no faster after more")
	t.player.receive_knockback_rpc(Vector3(0, 1, -1))  # from behind, so it slows nothing
	_tick()
	t.check_eq(m.bhop_count, 0, "a hit ends the streak")
	return true


func _drop_near_edge(z: float) -> void:
	_set_up(z)
	t.player.global_position.y += 0.02
	while not m.on_floor():
		_tick()


# --- early -------------------------------------------------------------------


# Drops onto the floor with space held on ticks [from, to) before the landing tick
# (0 = the tick that lands), then runs on. Returns the path.
func _drop(from: int, to: int) -> PackedVector3Array:
	var land := 0
	for measuring: bool in [true, false]:
		_set_up()
		t.player.global_position.y += 0.3
		var path := PackedVector3Array()
		for i in 120:
			_hold(not measuring and i >= land - from and i < land - to)
			_tick()
			path.append(t.player.global_position)
			if measuring and m.on_floor():
				land = i
				break
		if not measuring:
			return path
	return PackedVector3Array()


func test_early_tap_jumps_like_holding() -> bool:
	# Held up to and with the tick after landing, the one that jumps.
	var held := _drop(20, -2)
	var held_count := m.bhop_count
	t.check_eq(jumps, 1, "holding jumps")
	for gone in range(0, BUFFER_TICKS):
		var path := _drop(gone + 4, gone)
		t.check_eq(jumps, 1, "a tap let go %d ticks before landing jumps" % gone)
		t.check(path == held, "exactly like holding")
		t.check_eq(m.bhop_count, held_count, "chain included")
	_drop(BUFFER_TICKS + 6, BUFFER_TICKS + 2)
	t.check_eq(jumps, 0, "an older tap is forgotten")
	return true


func test_one_tap_is_one_jump() -> bool:
	_drop(6, 3)
	_tick(200)
	t.check_eq(jumps, 1, "one tap before landing, one jump")
	_set_up()
	_tick()
	_hold(true, STILL)
	_tick()
	while t.player.velocity.y > -PlayerMovement.JUMP_VELOCITY + 0.6:
		_tick()
	_hold(false, STILL)
	_tick(60)
	t.check_eq(jumps, 1, "a press that jumped, let go just before landing, is used up")
	return true


# --- unchanged ---------------------------------------------------------------


func test_held_hops_are_unchanged() -> bool:
	var paths: Array[PackedVector3Array] = []
	var right: Array[Key] = [KEY_W, KEY_D]
	for enabled: bool in [true, false]:
		_set_up()
		m.assist.enabled = enabled
		var path := PackedVector3Array()
		for i in RUN_TICKS * 2:
			_hold(true, FORWARD if i % 200 < 120 else right)
			_tick()
			path.append(t.player.global_position)
		t.check(jumps > 5, "it hops (%d)" % jumps)
		paths.append(path)
	t.check(paths[0] == paths[1], "the same position on every tick")
	return true


func test_scripted_players_get_no_help() -> bool:
	_set_up()
	m.bhop_enabled = false
	_walk_off()
	_hold(true)
	_tick()
	_hold(false)
	_tick(RUN_TICKS)
	t.check_eq(jumps, 0, "no late jump")
	_set_up()
	m.bhop_enabled = false
	t.player.global_position.y += 0.02
	_hold(true)
	_tick(2)
	_hold(false)
	_tick(60)
	t.check_eq(jumps, 0, "no early one")
	return true


func test_landed_and_jumped_are_told() -> bool:
	_set_up()
	while not m.on_floor():
		_tick()
	landings.clear()
	_hold(true, STILL)
	var ground_ticks := 0
	for i in 400:
		_tick()
		ground_ticks += 1 if m.on_floor() else 0
	t.check(jumps >= 4, "hops in place (%d)" % jumps)
	t.check_eq(landings.size(), ground_ticks, "every one-tick landing is told")
	for speed: float in landings:
		t.check(absf(speed - PlayerMovement.JUMP_VELOCITY) < 0.15, "at the speed it fell (%.2f m/s)" % speed)
	return true
