class_name SwingBufferTests
extends RefCounted

## PlayerInput keeps a swing clicked just before the cooldown ends, swings it the
## moment it does and never sooner. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_a_late_click_swings_when_the_cooldown_ends",
	"test_an_early_click_is_lost",
	"test_a_kept_click_is_dropped",
	"test_replays_keep_nothing",
	"test_a_replays_clock_counts_ticks",
	"test_last_attack_heavy_tells_the_swing",
]
## When (seconds before the cooldown ends) the tests click, inside SWING_BUFFER.
const JUST_BEFORE := 0.05

var t: TestRunner
var input: PlayerInput


func _init(runner: TestRunner) -> void:
	t = runner


# Swings light with the bat and waits until `before_end` seconds of its cooldown are left.
# Returns when it swung (last_attack_ms).
func _swing_and_wait(before_end: float) -> int:
	input = t.player.player_input
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	t.player.held_items.equip(HeldItems.BAT)
	await _wait_for_ready()
	_click(MOUSE_BUTTON_LEFT)
	var swung := input.last_attack_ms
	while input._cooldown_ends_ms - Time.get_ticks_msec() > int(before_end * 1000.0):
		await t.process_frame
	return swung


func _wait_for_ready() -> void:
	while not input._can_attack:
		await t.process_frame


func _click(button: MouseButton) -> void:
	for pressed: bool in [true, false]:
		var event := InputEventMouseButton.new()
		event.button_index = button
		event.pressed = pressed
		input.handle(event)


# Waits well past the end of the cooldown; true if a second swing came.
func _swung_again(since: int) -> bool:
	await t.create_timer(PlayerInput.SWING_BUFFER * 2.0).timeout
	return input.last_attack_ms != since


func test_a_late_click_swings_when_the_cooldown_ends() -> bool:
	for heavy: bool in [false, true]:
		var first := await _swing_and_wait(JUST_BEFORE)
		_click(MOUSE_BUTTON_RIGHT if heavy else MOUSE_BUTTON_LEFT)
		t.check(input._swing_kept, "the click is kept (heavy %s)" % heavy)
		t.check_eq(input.last_attack_ms, first, "and doesn't swing yet")
		t.check(await _swung_again(first), "it swings by itself")
		t.check_eq(input.last_attack_heavy, heavy, "the kind that was clicked")
		var apart := input.last_attack_ms - first
		# The timer counts whole frames, so it may be a frame off the clock.
		t.check(apart >= int(AttackRules.LIGHT_COOLDOWN * 1000.0) - 20, "after the cooldown (%d ms)" % apart)
		var second := input.last_attack_ms
		await _wait_for_ready()
		t.check(not await _swung_again(second), "one click, one swing")
	return true


func test_an_early_click_is_lost() -> bool:
	var first := await _swing_and_wait(PlayerInput.SWING_BUFFER + 0.1)
	_click(MOUSE_BUTTON_LEFT)
	t.check(not input._swing_kept, "too early to keep")
	await _wait_for_ready()
	t.check(not await _swung_again(first), "so it never swings")
	return true


func _stun_heavily() -> void:
	t.player.stun_left = AttackRules.STUN_TIME
	t.player.stun_heavy = true


func test_a_kept_click_is_dropped() -> bool:
	var reasons: Dictionary[String, Callable] = {
		"switching item": func() -> void: t.player.held_items.equip(HeldItems.BUILD),
		"charging a throw": func() -> void: input._start_charge(HeldItems.BAT),
		"a heavy stun": _stun_heavily,
		"the shop": func() -> void: t.player.player_hud.shop.toggle(),
		"waiting to respawn": func() -> void: t.player.movement.respawn_left = 1.0,
		"a respawn": func() -> void: t.player.respawn_rpc(),
	}
	for reason: String in reasons:
		var first := await _swing_and_wait(JUST_BEFORE)
		_click(MOUSE_BUTTON_LEFT)
		t.check(input._swing_kept, "kept before %s" % reason)
		reasons[reason].call()
		await t.process_frame
		t.check(not input._swing_kept, "%s drops it" % reason)
		t.check(not await _swung_again(first), "and nothing swings after %s" % reason)
		input.cancel_charge()
		t.player.stun_left = 0.0
		t.player.movement.respawn_left = 0.0
		if t.player.player_hud.shop.is_open():
			t.player.player_hud.shop.close()
	return true


func test_replays_keep_nothing() -> bool:
	t.player.movement.bhop_enabled = false
	var first := await _swing_and_wait(JUST_BEFORE)
	_click(MOUSE_BUTTON_LEFT)
	t.check(not await _swung_again(first), "without bunny hops (the old bots' line) a click in the cooldown is lost")
	return true


func test_a_replays_clock_counts_ticks() -> bool:
	t.check(absi(ReplayClock.now_ms() - Time.get_ticks_msec()) <= 1, "in play it is the real clock")
	ReplayClock.tick = Engine.physics_ticks_per_second * 2
	t.check_eq(ReplayClock.now_ms(), 2000, "in a replay two seconds of ticks are two seconds")
	ReplayClock.tick = -1
	return true


func test_last_attack_heavy_tells_the_swing() -> bool:
	await _swing_and_wait(0.0)
	t.check(not input.last_attack_heavy, "light")
	await _wait_for_ready()
	_click(MOUSE_BUTTON_RIGHT)
	t.check(input.last_attack_heavy, "heavy")
	input._start_charge(HeldItems.BAT)
	input._release_throw()
	t.check(not input.last_attack_heavy, "a throw is no heavy swing")
	return true
