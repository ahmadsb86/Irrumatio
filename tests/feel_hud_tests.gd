class_name FeelHudTests
extends RefCounted

## Timing of the on-screen feedback: fast in, eased out, over when it is over, and
## the same at any frame rate. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_easing_ends_where_it_should",
	"test_damage_numbers_rise_fast_then_slow",
	"test_damage_numbers_stay_below_the_ko_name",
	"test_marker_is_stronger_for_heavier_hits",
	"test_impulse_tells_where_it_came_from",
	"test_hit_arc_points_at_the_source",
	"test_hit_feedback_rests_when_done",
	"test_full_charge_confirms_once",
	"test_taking_the_flag_flares_once",
	"test_capture_glow_ends",
	"test_vignette_ignores_the_frame_rate",
	"test_ko_banner_ends",
]
const FRAME := 1.0 / 60.0
## Rows of pixels kept free between the KO name and the numbers' letters.
const CLEAR_OF_NAME := 4.0

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_easing_ends_where_it_should() -> bool:
	t.check_eq(FeelEase.out_cubic(0.0), 0.0, "ease-out starts at 0")
	t.check_eq(FeelEase.out_cubic(2.0), 1.0, "and stays at 1 afterwards")
	t.check(FeelEase.out_cubic(0.3) > 0.6, "it is quick at first")
	t.check_eq(FeelEase.fall(1.5), 0.0, "a fall ends at nothing")
	t.check_eq(FeelEase.hold_fade(0.2, 0.3, 0.2), 1.0, "a hold is full strength")
	t.check_eq(FeelEase.hold_fade(0.5, 0.3, 0.2), 0.0, "until its fade is over")
	var halves := FeelEase.approach(FeelEase.approach(0.0, 1.0, 20.0, 0.01), 1.0, 20.0, 0.01)
	t.check(is_equal_approx(halves, FeelEase.approach(0.0, 1.0, 20.0, 0.02)), "two half frames make a whole one")
	return true


func test_damage_numbers_rise_fast_then_slow() -> bool:
	var hits := _hits(Vector2(1152, 648))
	hits.on_opponent_hurt(t.player, PlayerHealth.HIT_DAMAGE, true)
	var heights: Array[float] = []
	while true:
		hits.update(FRAME)
		if hits._numbers.is_empty():
			break
		heights.append(hits._number_place(hits._numbers[0]).y)
	t.check(heights.size() > 40, "a number stays long enough to read")
	var always_up := true
	for i in range(1, heights.size()):
		always_up = always_up and heights[i] < heights[i - 1]
	t.check(always_up, "it only ever rises")
	var middle := heights.size() / 2
	var early := heights[0] - heights[middle]
	t.check(early > 4.0 * (heights[middle] - heights[-1]), "nearly all of it in the first half")
	hits.get_parent().free()
	return true


func test_damage_numbers_stay_below_the_ko_name() -> bool:
	t.player.camera.rotation.x = -0.6  # what you hit is off the top of the screen
	for window: Vector2 in [Vector2(1152, 648), Vector2(2560, 1440)]:
		var hits := _hits(window)
		var ahead := t.player.camera.global_position - t.player.global_basis.z * 3.0
		hits._number(ahead + Vector3.UP * 0.5, "-20", true)
		hits.update(FRAME)
		var start := hits._number_place(hits._numbers[0]).y
		t.check(is_equal_approx(start, hits.size.y * HitFeedback.NUMBER_TOP), "it starts at the highest place allowed")
		var highest := INF
		while not hits._numbers.is_empty():
			highest = minf(highest, hits._number_place(hits._numbers[0]).y)
			hits.update(FRAME)
		var letters := HudStyle.font(HudStyle.SEMIBOLD).get_ascent(HitFeedback.NUMBER_SIZE + 4)
		var name_line := hits.size.y * KoBanner.CENTRE_Y + KoBanner.RADIUS + KoBanner.NAME_GAP
		var name_bottom := name_line + HudStyle.font(HudStyle.SEMIBOLD).get_descent(KoBanner.NAME_SIZE)
		t.check(highest - letters > name_bottom + CLEAR_OF_NAME, "a number clears the KO name at %s" % window)
		hits.get_parent().free()
	return true


func test_marker_is_stronger_for_heavier_hits() -> bool:
	var hits := _hits(Vector2(1152, 648))
	t.player.stun_heavy = false
	hits.on_opponent_hurt(t.player, 10.0, false)
	t.check(not hits._marker_shows(), "someone else's hit shows no marker")
	hits.on_opponent_hurt(t.player, 10.0, true)
	t.check_eq(hits._marker_kind, HitFeedback.Marker.LIGHT, "a light hit")
	var light := _marker_seconds(hits)
	t.player.stun_heavy = true
	hits.on_opponent_hurt(t.player, 10.0, true)
	t.check_eq(hits._marker_kind, HitFeedback.Marker.HEAVY, "a heavy hit")
	var heavy := _marker_seconds(hits)
	hits.on_opponent_down(t.player, false, true)
	t.check_eq(hits._marker_kind, HitFeedback.Marker.KO, "a knockout")
	var ko := _marker_seconds(hits)
	t.check(light < heavy and heavy < ko, "each stays longer than the last")
	hits.get_parent().free()
	return true


func test_impulse_tells_where_it_came_from() -> bool:
	var hits := _hits(Vector2(1152, 648))
	var heard: Array[Vector3] = []
	hits.pushed.connect(func(from: Vector3) -> void: heard.append(from))
	hits.on_impulse(Vector3(1, 2, 3))
	t.check_eq(heard, [Vector3(1, 2, 3)] as Array[Vector3], "pushed fires once with the blast's place")
	hits.get_parent().free()
	return true


func test_hit_arc_points_at_the_source() -> bool:
	var hits := _hits(Vector2(1152, 648))
	t.player.rotation.y = 0.0
	var ahead := t.player.global_position + Vector3(0, 0, -0.4)
	t.check(absf(angle_difference(hits.arc_angle(ahead), -PI * 0.5)) < 0.01, "ahead is the top of the screen")
	t.player.camera.rotation.x = 1.2
	t.check(absf(angle_difference(hits.arc_angle(ahead), -PI * 0.5)) < 0.01, "also while looking up")
	t.player.rotation.y = PI * 0.5  # a quarter turn to the left
	t.check(absf(angle_difference(hits.arc_angle(ahead), 0.0)) < 0.01, "turning left moves it to the right")
	hits.get_parent().free()
	return true


func test_hit_feedback_rests_when_done() -> bool:
	var hits := _hits(Vector2(1152, 648))
	await t.process_frame
	await t.process_frame
	var draws := _count_draws(hits)
	hits.on_self_hurt(10.0, Vector3(5, 0, 5))
	for i in 10:
		hits.update(0.05)
		await t.process_frame
	t.check(draws[0] >= 9, "it draws every frame while something shows")
	hits.update(2.0)  # one long frame past the end
	await t.process_frame
	await t.process_frame
	var after := draws[0]
	t.check_eq(after, 11, "one more frame wipes the last of it")
	for i in 5:
		hits.update(FRAME)
		await t.process_frame
	t.check_eq(draws[0], after, "then nothing is drawn again")
	hits.get_parent().free()
	return true


func test_full_charge_confirms_once() -> bool:
	var bar := ChargeBar.new()
	t.root.add_child(bar)
	bar.set_process(false)
	bar.update(0.6)
	t.check_eq(bar.thicker(), 0.0, "plain while charging")
	bar.update(1.0)
	t.check_eq(bar.thicker(), ChargeBar.FULL_THICKER, "thick the moment it is full")
	var last := bar.thicker()
	var settles := true
	while bar.is_processing():
		bar._process(FRAME)
		bar.update(1.0)
		settles = settles and bar.thicker() <= last
		last = bar.thicker()
	t.check(settles, "it only gets thinner")
	t.check_eq(last, 0.0, "back to its own size, held or not")
	bar.update(-1.0)
	bar.update(0.0)
	t.check_eq(bar.thicker(), 0.0, "a new charge starts plain")
	bar.update(1.0)
	t.check(bar.thicker() > 0.0, "and confirms again")
	bar.free()
	return true


func test_taking_the_flag_flares_once() -> bool:
	var flags := _flags()
	flags.update(FlagHud.State.HOME, FlagHud.State.CARRIED, true)
	var peak := 0.0
	var peak_at := 0.0
	for i in 60:
		flags._process(FRAME)
		flags.update(FlagHud.State.HOME, FlagHud.State.CARRIED, true)
		if flags.carry_alpha() > peak:
			peak = flags.carry_alpha()
			peak_at = (i + 1) * FRAME
	t.check(peak > FlagHud.GLOW_ALPHA * 1.3, "it flares past its resting level")
	t.check(peak_at <= 0.1, "within a tenth of a second")
	t.check(is_equal_approx(flags.carry_alpha(), FlagHud.GLOW_ALPHA), "and settles on it")
	await t.process_frame
	await t.process_frame
	var draws := _count_draws(flags)
	for i in 5:
		flags._process(FRAME)
		await t.process_frame
	t.check_eq(draws[0], 0, "carrying on costs no redraws")
	flags.update(FlagHud.State.HOME, FlagHud.State.HOME, false)
	for i in 30:
		flags._process(FRAME)
	t.check_eq(flags.carry_alpha(), 0.0, "it is gone soon after you lose the flag")
	flags.free()
	return true


func test_capture_glow_ends() -> bool:
	var flags := _flags()
	t.check_eq(flags.capture_alpha(), 0.0, "no glow before a capture")
	flags.update(FlagHud.State.DROPPED, FlagHud.State.HOME)
	flags.update(FlagHud.State.HOME, FlagHud.State.HOME)
	t.check_eq(flags.capture_alpha(), 0.0, "a returned flag is no capture")
	for mine: bool in [true, false]:
		flags.on_capture(mine)
		t.check_eq(flags._capture_color, HudStyle.ACCENT if mine else HudStyle.DANGER, "the scorer's colour")
		flags._process(FlagHud.CAPTURE_IN_TIME)
		t.check(is_equal_approx(flags.capture_alpha(), FlagHud.CAPTURE_ALPHA), "bright at once")
		flags._process(FlagHud.CAPTURE_OUT_TIME)
		t.check(flags.capture_alpha() < 0.001, "and over")
	flags._process(FRAME)
	await t.process_frame
	await t.process_frame
	var draws := _count_draws(flags)
	for i in 5:
		flags._process(FRAME)
		await t.process_frame
	t.check_eq(draws[0], 0, "nothing is drawn after it")
	flags.free()
	return true


func test_vignette_ignores_the_frame_rate() -> bool:
	var alphas: Array[float] = []
	for frames: int in [6, 24]:
		var vignette := KnockbackVignette.new()
		for i in frames:
			vignette.update(0.05 / frames, true, KnockbackVignette.IMPULSE_COLOR)
		alphas.append(vignette.modulate.a)
		vignette.update(0.05, false, KnockbackVignette.LIGHT_COLOR)
		var color := Color(vignette.modulate, 1.0)
		t.check(color.is_equal_approx(KnockbackVignette.IMPULSE_COLOR), "it fades out in the colour it had")
		vignette.update(1.0, false, KnockbackVignette.LIGHT_COLOR)
		t.check(not vignette.visible, "and is gone")
		vignette.free()
	t.check(alphas[0] > 0.8, "nearly full after 0.05 s")
	t.check(is_equal_approx(alphas[0], alphas[1]), "at any frame rate")
	return true


func test_ko_banner_ends() -> bool:
	var banner := KoBanner.new()
	t.root.add_child(banner)
	banner.show_ko("Player 002")
	banner._tween.custom_step(KoBanner.POP_TIME)
	t.check_eq(banner._alpha, 1.0, "in within its pop")
	t.check_eq(banner._scale, 1.0, "at its own size")
	banner._tween.custom_step(KoBanner.HOLD_TIME)
	t.check_eq(banner._alpha, 1.0, "it holds")
	banner._tween.custom_step(KoBanner.FADE_TIME)
	t.check_eq(banner._alpha, 0.0, "and fades to nothing")
	banner.free()
	return true


# --- helpers -----------------------------------------------------------------


# A HitFeedback on its own, laid out as HudScale would in a window this big.
func _hits(window: Vector2) -> HitFeedback:
	var holder := Control.new()
	t.root.add_child(holder)
	holder.scale = Vector2.ONE * HudScale.factor_for(window)
	holder.size = window / holder.scale
	var hits := HitFeedback.new(t.player)
	holder.add_child(hits)
	return hits


# A FlagHud that only moves when a test moves it.
func _flags() -> FlagHud:
	var flags := FlagHud.new()
	t.root.add_child(flags)
	flags.set_process(false)
	return flags


func _marker_seconds(hits: HitFeedback) -> float:
	var frames := 0
	while hits._marker_shows():
		hits.update(FRAME)
		frames += 1
	return frames * FRAME


# Counts in element 0 how often `item` is drawn from now on.
func _count_draws(item: CanvasItem) -> Array[int]:
	var count: Array[int] = [0]
	item.draw.connect(func() -> void: count[0] += 1)
	return count
