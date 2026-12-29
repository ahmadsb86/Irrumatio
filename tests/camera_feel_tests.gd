class_name CameraFeelTests
extends RefCounted

## The camera the player looks through (feel/): it is knocked about but never turns off
## the line of aim, its shake dies away at any frame rate, it can be switched off, and
## it glides over steps. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_shake_never_turns_the_aim",
	"test_looking_is_never_behind",
	"test_knocks_die_away_alike_at_any_frame_rate",
	"test_knocks_stay_small",
	"test_shake_can_be_switched_off",
	"test_a_hop_is_a_soft_landing",
	"test_a_step_is_glided_over_and_a_teleport_is_not",
	"test_a_swing_is_felt_when_it_arrives",
]

const FRAME := 1.0 / 60.0

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func _view() -> FeelCamera:
	return t.player.player_hud.camera_feel.camera


func _off_aim() -> float:
	return rad_to_deg(_view().global_basis.z.angle_to(t.player.camera.global_basis.z))


func _everything(moves: CameraMoves) -> void:
	moves.land(12.0)
	moves.give_hit(true, true)
	moves.take_hit(true, Vector3(-1.0, 0.0, 0.3))
	moves.knock_out()
	moves.blast()


func test_shake_never_turns_the_aim() -> bool:
	var eye := t.player.camera
	eye.rotation.x = -0.4
	t.player.rotation.y = 0.7
	var before := eye.global_transform
	_everything(_view().moves)
	var most := 0.0
	var tilted := 0.0
	for i in 40:
		_view().follow(FRAME)
		most = maxf(most, _off_aim())
		tilted = maxf(tilted, absf(_view().moves.tilt))
	t.check(most < 0.05, "the middle of the picture stays on the line of aim (%.3f degrees off)" % most)
	t.check(tilted > deg_to_rad(1.0), "while it is really being shaken")
	t.check_eq(eye.global_transform, before, "and the eye that aims does not move at all")
	return true


func test_looking_is_never_behind() -> bool:
	for i in 10:
		t.player.rotation.y += 0.5
		t.player.camera.rotation.x = 0.1 * i - 0.5
		_view().follow(FRAME)
		t.check(_off_aim() < 0.05, "a turn shows whole on the frame it is made")
	return true


func test_knocks_die_away_alike_at_any_frame_rate() -> bool:
	var ends: Array[Vector3] = []
	for rate: int in [30, 60, 240]:
		var spring := FeelSpring.new(0.022)
		spring.kick(Vector3.RIGHT, 0.07)
		for i in roundi(rate * 0.1):
			spring.tick(1.0 / rate)
		ends.append(spring.value)
	t.check(ends[0].is_equal_approx(ends[1]) and ends[1].is_equal_approx(ends[2]), "30, 60 and 240 fps agree")
	var moves := CameraMoves.new()
	_everything(moves)
	for i in 60:
		moves.tick(FRAME, false)
	t.check(moves.offset.length() < 0.0001 and absf(moves.tilt) < 0.0001, "all of it is over within a second")
	return true


func test_knocks_stay_small() -> bool:
	var moves := CameraMoves.new()
	for i in 200:
		_everything(moves)
		moves.tick(1.0 / 144.0, true)
		if moves.offset.z < -CameraMoves.FORWARD_MOST - 0.0001 or moves.offset.y < -CameraMoves.DOWN_MOST - 0.0001:
			t.check(false, "further than allowed: %s" % moves.offset)
		if absf(moves.tilt) > CameraMoves.TILT_MOST + 0.0001:
			t.check(false, "tilted further than allowed")
	t.check(true, "however much happens at once")
	return true


func test_shake_can_be_switched_off() -> bool:
	FeelCamera.shake_on = false
	_everything(_view().moves)
	_view().follow(FRAME)
	_view().follow(FRAME)
	var still := _view().global_transform.is_equal_approx(t.player.camera.global_transform)
	FeelCamera.shake_on = true
	t.check(still, "the view is exactly the eye's")
	return true


func test_a_hop_is_a_soft_landing() -> bool:
	var hop := CameraMoves.new()
	var fall := CameraMoves.new()
	hop.land(PlayerMovement.JUMP_VELOCITY)
	fall.land(12.0)
	var low := Vector2.ZERO
	for i in 60:
		hop.tick(1.0 / 240.0, false)
		fall.tick(1.0 / 240.0, false)
		low = low.min(Vector2(hop.offset.y, fall.offset.y))
	t.check(low.x < -0.008 and low.x > -0.015, "a hop dips about a centimetre (%.1f mm)" % (low.x * 1000.0))
	t.check(low.y < low.x * 2.0, "a long fall a good deal more (%.1f mm)" % (low.y * 1000.0))
	return true


func test_a_step_is_glided_over_and_a_teleport_is_not() -> bool:
	var view := _view()
	view.set_physics_process(false)
	var from := t.player.global_position
	view._cut(from)
	view._was_on_floor = true
	t.player.global_position = from + Vector3(0.017, 0.1, 0.0)
	view._physics_process(FRAME)
	view.follow(0.0)
	var up := view.global_position.y - t.player.camera.global_position.y
	t.check(up < -0.07, "the view is still low right after a step up (%.3f)" % up)
	for i in 20:
		view.follow(FRAME)
	t.check(absf(view.global_position.y - t.player.camera.global_position.y) < 0.02, "and soon there")
	t.player.global_position = from + Vector3(3.0, 1.0, 0.0)
	view._physics_process(FRAME)
	view.follow(0.0)
	t.check(view.global_position.is_equal_approx(t.player.camera.global_position), "a teleport shows at once")
	return true


func test_a_swing_is_felt_when_it_arrives() -> bool:
	var feel := t.player.player_hud.camera_feel
	t.player.set_process(false)
	feel.camera.moves.stop()
	feel.update(FRAME, t.player)  # anybody in reach will do
	t.player.player_input.last_attack_ms = Time.get_ticks_msec() + 1
	feel.update(0.0, t.player)
	t.check_eq(feel.camera.moves.tilt, 0.0, "nothing on the click itself")
	for i in 12:
		feel.update(0.01, t.player)
	t.check(feel.camera.moves.tilt > 0.0, "a knock once the bat is there")
	t.player.set_process(true)
	return true
