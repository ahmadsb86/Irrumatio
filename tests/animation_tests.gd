class_name AnimationTests
extends RefCounted

## The animations' promises: others see what a hand holds and does, a foot on the
## ground stays put, nothing jumps between two moves, the frame rate changes nothing,
## and a thrown bat's looks leave its flight alone. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_others_learn_every_move",
	"test_others_learn_what_is_held",
	"test_an_opponent_shows_the_news",
	"test_nonsense_from_the_network_is_harmless",
	"test_a_standing_foot_never_slides",
	"test_nothing_jumps_between_moves",
	"test_no_wrist_flips_in_a_move",
	"test_springs_ignore_the_frame_rate",
	"test_heavy_swing_sticks_on_a_piece_it_breaks",
	"test_thrown_bat_keeps_its_path",
	"test_feet_never_jump_when_a_run_stops",
	"test_my_step_is_the_low_point_of_the_hand",
	"test_a_heavy_swing_is_one_stiff_arm_that_holds",
	"test_a_light_swing_is_a_little_dip",
	"test_the_heavy_bat_goes_round_in_one_arc",
	"test_building_never_moves_the_arm",
]

const STAND_Y := -0.6
const FRAME := 1.0 / 60.0
## The furthest a hand may go in one frame between moves (body units, 1 = 0.3 m), and
## the most a planted foot may move.
const HAND_MOST := 0.3
const FOOT_MOST := 0.001
## The furthest a wrist may turn (radians) in this many seconds of a swing.
const CLOSE_LOOK := 0.005
const WRIST_MOST := 0.35
## How far a light swing takes the hand down (view metres), and the most it may rise on the way.
const DIP_LEAST := 0.05
const DIP_MOST := 0.15
const NO_RISE := 0.0005
## The furthest a foot goes in a frame (figure's units).
const FOOT_FAST := 0.2

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# Another player, as its opponents see it.
func _opponent() -> Player:
	var p := t.PLAYER_SCENE.instantiate() as Player
	p.name = "2"
	t.root.add_child(p)
	p.set_physics_process(false)
	p.global_position = Vector3(0, STAND_Y, -1.0)
	p.sync_position = p.global_position
	p.playback_path = "idle"
	p.sync_item = 1
	p.animation.update_remote(FRAME)
	p.animation.body.set_process(false)
	return p


func test_others_learn_every_move() -> bool:
	var seen: Array[BodyMotion.Move] = []
	t.player.animation.acted.connect(func(move: BodyMotion.Move) -> void: seen.append(move))
	var before := t.player.sync_act
	var motion := t.player.held_items.motion
	motion.play_stab()
	var first := t.player.sync_act
	motion.play_stab()
	t.check(first != before and t.player.sync_act != first, "the same swing twice is news twice")
	motion.play_heavy()
	motion.play_throw()
	var moves := BodyMotion.Move
	t.check_eq(seen, [moves.LIGHT, moves.LIGHT, moves.HEAVY, moves.THROW] as Array[BodyMotion.Move], "each by its name")
	motion.tick(1.0)
	seen.clear()
	t.player.held_items.windup.amount = 0.5
	motion.tick(FRAME)
	t.player.held_items.windup.amount = 0.0
	motion.tick(FRAME)
	t.check_eq(seen, [moves.DRAW, moves.NONE] as Array[BodyMotion.Move], "a throw held back, and given up")
	return true


func test_others_learn_what_is_held() -> bool:
	var held := t.player.held_items
	held.set_has_bat(true)
	held.equip(HeldItems.BUILD)
	t.player.animation.update_owned()
	t.check_eq(PlayerAnimation.item_for(t.player.sync_item), HeldItems.BUILD, "the build tool")
	held.equip(HeldItems.BAT)
	t.player.animation.update_owned()
	t.check_eq(PlayerAnimation.item_for(t.player.sync_item), HeldItems.BAT, "the bat")
	held.set_has_bat(false)
	t.player.animation.update_owned()
	t.check_eq(PlayerAnimation.item_for(t.player.sync_item), "", "bare fists once it is gone")
	return true


func test_an_opponent_shows_the_news() -> bool:
	var other := _opponent()
	var body := other.animation.body
	body._process(FRAME)
	t.check_eq(body._items.item, HeldItems.BAT, "it holds what it was said to hold")
	other.sync_act = PlayerAnimation.ACT_BASE + BodyMotion.Move.HEAVY
	other.animation.update_remote(FRAME)
	t.check_eq(body._move, BodyMotion.Move.HEAVY, "it swings when told")
	for i in 60:
		body._process(FRAME)
	other.animation.update_remote(FRAME)
	t.check_eq(body._move, BodyMotion.Move.NONE, "once")
	other.sync_look = 0.7
	other.animation.update_remote(FRAME)
	t.check(is_equal_approx(body.weight.look, 0.7), "and looks where it looks")
	return true


func test_nonsense_from_the_network_is_harmless() -> bool:
	var other := _opponent()
	for item: int in [-5, 99]:
		other.sync_item = item
		other.sync_act = -item * 7 + 7
		other.sync_look = NAN
		other.animation.update_remote(FRAME)
		other.animation.body._process(FRAME)
	t.check_eq(PlayerAnimation.item_for(99), "", "an unknown item is an empty hand")
	t.check(is_finite(other.animation.body.weight.look), "a broken look is left out")
	return true


func test_a_standing_foot_never_slides() -> bool:
	var gait := BodyGait.new()
	var frame := Transform3D.IDENTITY
	gait.plant(frame)
	var worst := 0.0
	var steps := 0
	var spots: Array[Vector3] = [gait.spot(0), gait.spot(1)]
	for i in 240:
		var speed := 9.0 if i < 120 else 4.0
		frame.origin.z += speed * FRAME
		var down: Array[bool] = [gait._planted[0], gait._planted[1]]
		gait.tick(FRAME, frame, Vector3(0, 0, speed), 0.0)
		if gait.landed >= 0:
			steps += 1
		for side in 2:
			if down[side] and gait._planted[side]:
				worst = maxf(worst, spots[side].distance_to(gait.spot(side)))
			spots[side] = gait.spot(side)
	t.check(steps > 10, "it takes steps")
	t.check(worst < FOOT_MOST, "a foot stays where it came down until it leaves")
	return true


func test_nothing_jumps_between_moves() -> bool:
	var other := _opponent()
	var body := other.animation.body
	for i in 30:
		body._process(FRAME)
	var moves := BodyMotion.Move
	# Cut off early on purpose: the worst case for running one move into the next.
	for move: BodyMotion.Move in [moves.DRAW, moves.NONE, moves.PLACE, moves.DRAW, moves.NONE]:
		var worst := 0.0
		body.play(move)
		for i in 12:
			var before := body._carry.last.parts[BodyPose.Part.HAND_R]
			body._process(FRAME)
			worst = maxf(worst, before.distance_to(body._carry.last.parts[BodyPose.Part.HAND_R]))
		t.check(worst < HAND_MOST, "the hand goes smoothly into move %d (%.2f)" % [move, worst])
	return true


func test_springs_ignore_the_frame_rate() -> bool:
	for damping: float in [0.5, 1.0]:
		var slow := AnimSpring.new(18.0, damping)
		var fast := AnimSpring.new(18.0, damping)
		for i in 6:
			slow.tick(Vector3.ONE, 1.0 / 30.0)
		for i in 48:
			fast.tick(Vector3.ONE, 1.0 / 240.0)
		t.check(slow.value.is_equal_approx(fast.value), "30 and 240 frames a second end alike")
	return true


# The swing has to look at the piece before the hit takes it away.
func test_heavy_swing_sticks_on_a_piece_it_breaks() -> bool:
	t.player.rotation.y = 0.0
	t.player.camera.rotation.x = -0.9
	for i in 2:
		await t.physics_frame
	var cell: Variant = MeleeHitArea.find_piece_cell(t.player)
	t.check(cell != null, "there is a piece in reach")
	t.player.player_input._swing(true)
	t.check(not BuildWorld.of(t).has_piece(cell as Vector3), "the swing breaks it")
	t.check(t.player.held_items.motion._hits, "and the hand still sticks there for a blink")
	t.player.player_input._can_attack = true
	return true


func test_thrown_bat_keeps_its_path() -> bool:
	var bat := ThrownBat.new()
	t.root.add_child(bat)
	var from := Vector3(0, 5, 0)
	bat.launch(t.player, from, Vector3(0, 0, -10), false)
	bat.set_physics_process(false)
	t.check(bat.global_position.is_equal_approx(from), "it flies from the crosshair as before")
	t.check(bat._joiner.position.length() > 0.05, "but is seen leaving the hand")
	bat._physics_process(ThrownBat.JOIN_TIME)
	t.check(bat._joiner.position.is_zero_approx(), "and is soon where it really is")
	var drop := BatThrow.GRAVITY * ThrownBat.JOIN_TIME * ThrownBat.JOIN_TIME
	t.check(is_equal_approx(bat.global_position.y, from.y - drop), "falling as it always did")
	bat.free()
	return true


# Seen as a sudden roll of the fist: two keys whose wrists face opposite ways.
func test_no_wrist_flips_in_a_move() -> bool:
	var clips: Array[BodyClip] = [BodyMoves.stab(), BodyMoves.cut(), BodyBlows.haymaker(), BodyBlows.throw()]
	for n in clips.size():
		var worst := 0.0
		var last := Quaternion.IDENTITY
		for i in int(clips[n].length / CLOSE_LOOK) + 1:
			var now := clips[n]._at(i * CLOSE_LOOK)
			var hand := BodyRig._frame(now[BodyClip.HANDS + 5], now[BodyClip.HANDS + 6]).get_rotation_quaternion()
			if i > 0:
				worst = maxf(worst, last.angle_to(hand))
			last = hand
		t.check(worst < WRIST_MOST, "the wrist never flips in move %d (%.2f)" % [n, worst])
	return true


# Stopping while a foot was in the air used to put it down elsewhere in one frame.
func test_feet_never_jump_when_a_run_stops() -> bool:
	for frames: int in range(20, 34):
		var other := _opponent()
		var body := other.animation.body
		other.sync_velocity = Vector3(0.0, 0.0, -PlayerMovement.SPEED)
		for i in frames:
			body._process(FRAME)
		other.sync_velocity = Vector3.ZERO
		var worst := 0.0
		for i in 20:
			var before := body._carry.last.parts.duplicate()
			body._process(FRAME)
			for part: BodyPose.Part in [BodyPose.Part.FOOT_L, BodyPose.Part.FOOT_R]:
				worst = maxf(worst, before[part].distance_to(body._carry.last.parts[part]))
		t.check(worst < FOOT_FAST, "stopped after %d frames the feet move on evenly (%.2f)" % [frames, worst])
		other.free()
	return true


# The step that is heard and the lowest point of the hand's swing are one.
func test_my_step_is_the_low_point_of_the_hand() -> bool:
	var sway := HandSway.new(t.player)
	var flat := HandPose.new()
	var heights: Array[float] = []
	var steps: Array[int] = []
	sway.stepped.connect(func() -> void: steps.append(heights.size()))
	t.player.movement.measured_speed = PlayerMovement.SPEED
	for i in 180:
		sway.tick(FRAME)
		heights.append(-cos(sway._steps * 2.0))
	t.check(steps.size() >= 7 and steps.size() <= 9, "a step every 0.35 s, got %d in 3 s" % steps.size())
	for at: int in steps:
		t.check(heights[at] < -0.95, "the hand is low as the step is heard (%.2f)" % heights[at])
	t.check(sway.on(flat, 0.0).at.is_finite(), "and the pose is sound")
	return true


# Drawn back at once, through, and then held: the hold is what makes it feel heavy.
func test_a_heavy_swing_is_one_stiff_arm_that_holds() -> bool:
	for has_bat: bool in [true, false]:
		var home := HandMoves.rest(HeldItems.BAT, has_bat)
		var clip := HandMoves.cut(home) if has_bat else HandMoves.haymaker(home)
		var loosest := 1.0
		for i in int(HandMoves.HEAVY_HOLD / CLOSE_LOOK):
			loosest = minf(loosest, clip.at(i * CLOSE_LOOK).stiff)
		t.check(loosest > 0.99, "the arm is straight until it goes home (%.2f)" % loosest)
		var stopped := clip.at(HandMoves.HEAVY_END + HandMoves.HEAVY_STOP)
		var held := clip.at(HandMoves.HEAVY_HOLD - HandMoves.HEAVY_STOP)
		t.check(stopped.at.distance_to(held.at) < 0.001, "it holds where it stops")
		t.check(is_zero_approx(clip.at(HandMoves.HEAVY_LENGTH).stiff), "and hangs loose again at rest")
	return true


# Mostly the arm, a little wrist, and nothing on it ever above where it rests.
func test_a_light_swing_is_a_little_dip() -> bool:
	var home := HandMoves.rest(HeldItems.BAT, true)
	var clip := HandMoves.stab(home)
	var arm := t.player.held_items.motion._arm
	var bones: Array[int] = [arm._bones[HandArm.HAND], arm._bones[HandArm.FORE]]
	arm.draw(home)
	var rest_y: Array[float] = []
	for bone in bones:
		rest_y.append(_seen_height(arm, bone))
	var lowest := home.at.y
	var rise := -1.0
	for i in int(clip.length / CLOSE_LOOK):
		var pose := clip.at(i * CLOSE_LOOK)
		lowest = minf(lowest, pose.at.y)
		arm.draw(pose)
		for n in bones.size():
			rise = maxf(rise, _seen_height(arm, bones[n]) - rest_y[n])
	t.check(rise < NO_RISE, "no part of the arm goes up on the screen (%.4f)" % rise)
	var dip := home.at.y - lowest
	t.check(dip > DIP_LEAST and dip < DIP_MOST, "the arm dips a little (%.3f m)" % dip)
	var down := clip.at(0.1)
	var by_arm := down.turn.angle_to(home.turn)
	var by_wrist := down.flick.get_angle()
	t.check(absf(by_arm / (by_arm + by_wrist) - 0.75) < 0.01, "three quarters arm, one quarter wrist")
	return true


# A bone's height as the player sees it (1 = as far up as away).
func _seen_height(arm: HandArm, bone: int) -> float:
	var camera := arm._skeleton.get_viewport().get_camera_3d()
	var at := arm._skeleton.global_transform * arm._skeleton.get_bone_global_pose(bone).origin
	var seen := camera.global_transform.affine_inverse() * at
	return seen.y / -seen.z


func test_building_never_moves_the_arm() -> bool:
	var held := t.player.held_items
	held.equip(HeldItems.BUILD)
	var motion := held.motion
	motion.tick(1.0)
	var before := motion._out.transform()
	motion.play_build()
	var turned := 0.0
	for i in 40:
		motion.tick(FRAME)
		turned = maxf(turned, motion._model.transform.basis.get_rotation_quaternion().get_angle())
		t.check(motion._out.transform().is_equal_approx(before), "the hand stays at rest")
	t.check(turned > PI * 0.8, "the tool goes round")
	t.check(motion._model.transform.is_equal_approx(Transform3D.IDENTITY), "and ends as it was")
	return true


# What the eye follows is the tip's path on the screen: a wave in it makes the swing look weak.
func test_the_heavy_bat_goes_round_in_one_arc() -> bool:
	var clip := HandMoves.cut(HandMoves.rest(HeldItems.BAT, true))
	var seen: Array[Vector2] = []
	var steps := 24
	for i in steps + 1:
		var pose := clip.at(lerpf(HandMoves.HEAVY_BACK, HandMoves.HEAVY_END, float(i) / steps))
		var tip := pose.at + Basis(pose.held()) * ViewmodelMotion.SMEAR_OUTER * HandArm.SIZE
		seen.append(Vector2(tip.x, tip.y) / -tip.z)
	var bent_back := 0.0
	for i in range(2, seen.size() - 1):
		bent_back = maxf(bent_back, (seen[i] - seen[i - 1]).angle_to(seen[i + 1] - seen[i]))
	t.check(bent_back < 0.01, "the trail only ever bends one way (%.3f)" % bent_back)
	var end := clip.at(HandMoves.HEAVY_HOLD)
	var arm := (end.at - HandArm.stiff_shoulder(end.at)).normalized()
	t.check((Basis(end.held()).y).angle_to(arm) < 0.02, "and ends with bat and arm in one line")
	t.check(end.in_line > 0.99, "the grip in the middle of the hand")
	return true
