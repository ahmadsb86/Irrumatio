class_name ViewmodelMotion
extends RefCounted

## Plays the first-person hand: which move is on (HandMoves), how one runs into the
## next, and what the hand holds while it does. Every frame the pose of the current move,
## or the hand's rest, gets the life of HandSway on top and is drawn by HandArm.
##
## A new move never waits for the last one and never jumps: whatever the hand was doing
## when it began, place and speed both, is carried along and fades within a few
## hundredths of a second. Swings that meet something stop there for a blink and
## make the time up in the follow-through, so no cooldown changes.
## Visual only and not synced. Owning peer only; never sends RPCs.

enum Move { REST, STAB, HEAVY, THROW, RISE, TOSS, LOWER, SMALL }

## Seconds the hand takes out of sight to swap things, and to bring the new one up.
const LOWER_TIME := 0.06
const RISE_TIME := 0.3
## A throw's follow-through this long is seen before the next thing comes up.
const THROW_SHOWN := 0.22
## The bat's flight in a toss, in seconds of the move (HandMoves.toss), how high it goes,
## how far through it is highest, and how hard it drops back.
const TOSS_FROM := 0.085
const TOSS_UNTIL := 0.285
const TOSS_HEIGHT := 0.2
const TOSS_APEX := 0.55
const TOSS_FALL_POWER := 2.6
## The bat turns about this point of itself, above the grip.
const TOSS_PIVOT := Vector3(0.0, 0.35, 0.0)
## How fast the last move's leftovers fade: into a swing, and otherwise (radians a second).
const CARRY_SWING := 75.0
const CARRY_SOFT := 24.0
## Seconds a swing sticks where it hits.
const STOP_LIGHT := 0.035
const STOP_HEAVY := 0.07
## The slowest frame drawn as one step.
const LONGEST_STEP := 1.0 / 30.0
## Two stabs closer together than this (seconds) are one run.
const RUN_GAP := 0.75
const SMEAR_STEPS := 4
## Where on the bat the smear starts and ends (its own metres).
const SMEAR_INNER := Vector3(0.0, 0.3, 0.0)
const SMEAR_OUTER := Vector3(0.0, 0.78, 0.0)
const TREMBLE := 0.0022
## The first-person hand is drawn on this render layer.
const VIEW_LAYER := 16

var sway: HandSway
var _player: Player
var _arm: HandArm
var _smear: BatSmear
var _windup: ArmWindup
var _move := Move.REST
var _clip: HandClip
var _time := 0.0
var _item := HeldItems.BAT
var _has_bat := false
var _model: Node3D
## What comes up next: [model, item, has_bat, toss], and seconds until it does.
var _next: Array = []
var _next_in := 0.0
var _second := false
var _since_stab := INF
var _stop_left := 0.0
var _stopped := 0.0
var _contact := 0.0
var _hits := false
var _seen_attack := -1
var _seen_cell: Variant = null
var _was_drawn := 0.0
## The hand before its sway, last frame, and how fast it went.
var _out: HandPose
var _speed := Vector3.ZERO
var _spin := Vector3.ZERO
## What is left of the move before.
var _left_at := AnimSpring.new(CARRY_SOFT)
var _left_turn := AnimSpring.new(CARRY_SOFT)
## Those leftovers as they were last frame, for the smear between the two.
var _was_left_at := Vector3.ZERO
var _was_left_turn := Vector3.ZERO
var _clock := 0.0


func _init(skeleton: Skeleton3D, windup: ArmWindup) -> void:
	_player = skeleton.owner as Player
	_windup = windup
	_arm = HandArm.new(skeleton)
	sway = HandSway.new(_player)
	_smear = BatSmear.new(VIEW_LAYER)
	var camera := skeleton.get_parent().get_parent()
	camera.add_child(_smear)
	# The arm is placed by code alone; the clips it used to play would only cost time.
	(camera.get_node("AnimationTree") as AnimationTree).active = false
	_out = HandMoves.rest(_item, _has_bat)


## Holds `model` (null: nothing) from now on. `raised`: the hand goes down for it and
## comes back up with it; the bat is tossed and caught on the way.
func take(model: Node3D, item: String, has_bat: bool, raised: bool) -> void:
	_next = [model, item, has_bat, model != null and item == HeldItems.BAT]
	if not raised:
		var toss := _move == Move.TOSS and model == _model
		_swap()
		if not toss and _move != Move.THROW:
			_start(Move.REST, null, CARRY_SOFT)
		return
	if _move == Move.THROW:
		_next_in = maxf(THROW_SHOWN - _time, 0.0)
		return
	_next_in = LOWER_TIME
	var home := _home()
	var clip := HandClip.new().key(0.0, _out).key(LOWER_TIME, HandMoves.below(home))
	_start(Move.LOWER, clip, CARRY_SOFT)


func play_stab() -> void:
	_swap()
	_second = not _second if _since_stab < RUN_GAP else false
	_since_stab = 0.0
	var clip := HandMoves.stab(_home(), _second) if _has_bat else HandMoves.punch(_home(), _second)
	_strike(Move.STAB, clip, HandMoves.LIGHT_CONTACT, STOP_LIGHT)


func play_heavy() -> void:
	_swap()
	var clip := HandMoves.cut(_home()) if _has_bat else HandMoves.haymaker(_home())
	_strike(Move.HEAVY, clip, HandMoves.HEAVY_CONTACT, STOP_HEAVY)


## What was held has just left the hand.
func play_throw() -> void:
	_swap()
	if _model:
		_model.visible = false
	_start(Move.THROW, HandMoves.throw(_home()), CARRY_SWING)


func play_drop() -> void:
	_start(Move.SMALL, HandMoves.drop(_home()), CARRY_SWING)


func play_place() -> void:
	_start(Move.SMALL, HandMoves.place(_home()), CARRY_SWING)


func is_equipping() -> bool:
	return _move in [Move.LOWER, Move.RISE, Move.TOSS]


func is_stabbing() -> bool:
	return _move == Move.STAB


func is_throwing() -> bool:
	return _move == Move.THROW


## Call once per rendered frame.
func tick(delta: float) -> void:
	_watch()
	var left := delta
	while left > 0.0:
		var step := minf(left, LONGEST_STEP)
		_step(step)
		left -= step
	_draw(delta)


# Heavy swings, throws and builds are told by what the player's other parts show.
func _watch() -> void:
	if _player == null or _player.player_input == null:
		return
	var attack := _player.player_input.last_attack_ms
	if attack != _seen_attack:
		_seen_attack = attack
		if _was_drawn > 0.0 or _item in [HeldItems.SMOKE, HeldItems.IMPULSE]:
			play_throw()
		elif _since_stab > 0.0:
			play_heavy()
	_was_drawn = _windup.amount
	var cell: Variant = _player.build_controller._sent_cell
	if cell != _seen_cell:
		_seen_cell = cell
		if cell != null and _item == HeldItems.BUILD and not is_equipping():
			play_place()


func _step(delta: float) -> void:
	_clock += delta
	_since_stab += delta
	sway.tick(delta)
	if not _next.is_empty():
		_next_in -= delta
		if _next_in <= 0.0:
			var toss := bool(_next[3])
			_swap()
			var home := _home()
			var clip := HandMoves.toss(home) if toss else HandMoves.rise(home, RISE_TIME)
			_start(Move.TOSS if toss else Move.RISE, clip, CARRY_SOFT)
	if _move != Move.REST:
		_time += _clip_time(delta)
		if _time >= _clip.length:
			_finish()
	_left_at.tick(Vector3.ZERO, delta)
	_left_turn.tick(Vector3.ZERO, delta)
	var before := _out
	_out = _carried(_raw(_time))
	_speed = (_out.at - before.at) / delta
	_spin = _turn_between(before.turn, _out.turn) / delta


# A swing that hits something stands still for a moment, then hurries to end on time.
func _clip_time(delta: float) -> float:
	if not _hits or _time + delta < _contact:
		return delta
	if _stop_left > 0.0:
		if _stop_left == _stopped:
			var hard := 1.0 if _move == Move.HEAVY else 0.55
			sway.knock(Vector3(0.012, 0.006, 0.034) * hard, Vector3(0.09, -0.05, 0.06) * hard)
		_stop_left -= delta
		return maxf(_contact - _time, 0.0)
	var rest := _clip.length - _contact
	return delta * rest / (rest - _stopped)


func _finish() -> void:
	var was := _move
	_start(Move.REST, null, CARRY_SOFT)
	if was == Move.THROW and _model and not _model.visible:
		if _next.is_empty():
			take(_model, _item, _has_bat, false)
			_start(Move.RISE, HandMoves.rise(_home(), RISE_TIME), CARRY_SOFT)


func _strike(move: Move, clip: HandClip, contact: float, stop: float) -> void:
	_start(move, clip, CARRY_SWING)
	_contact = contact
	_stopped = stop
	_stop_left = stop
	_hits = _player != null and _player.is_inside_tree() and _reaches_something()


func _reaches_something() -> bool:
	return MeleeHitArea.find_target(_player) != null or MeleeHitArea.find_piece_cell(_player) != null


# Starts a move, or the rest, from however the hand is now.
func _start(move: Move, clip: HandClip, fade: float) -> void:
	if _model and _move == Move.TOSS:
		_model.transform = Transform3D.IDENTITY
	_move = move
	_clip = clip
	_time = 0.0
	_hits = false
	var raw := _raw(0.0)
	var soon := _raw(LONGEST_STEP * 0.25)
	_left_at.speed = fade
	_left_turn.speed = fade
	_left_at.value = _out.at - raw.at
	_left_turn.value = _turn_between(raw.turn, _out.turn)
	_left_at.velocity = _speed - (soon.at - raw.at) / (LONGEST_STEP * 0.25)
	_left_turn.velocity = _spin - _turn_between(raw.turn, soon.turn) / (LONGEST_STEP * 0.25)
	if fade == CARRY_SWING:
		# Into a swing only the place is carried: old speed would bend its path.
		_left_at.velocity = Vector3.ZERO
		_left_turn.velocity = Vector3.ZERO
	_was_left_at = _left_at.value
	_was_left_turn = _left_turn.value


# Puts what was asked for in the hand now, if anything is waiting.
func _swap() -> void:
	if _next.is_empty():
		return
	if _model:
		_model.transform = Transform3D.IDENTITY
		_model.visible = false
	_model = _next[0] as Node3D
	_item = _next[1] as String
	_has_bat = bool(_next[2])
	_next = []
	if _model:
		_model.visible = true


func _home() -> HandPose:
	return HandMoves.rest(_item, _has_bat)


# The current move's own pose, `time` seconds in.
func _raw(time: float) -> HandPose:
	if _move != Move.REST:
		return _clip.at(time)
	var drawn := _windup.amount
	if drawn <= 0.0:
		return _home()
	var pose := HandMoves.drawn(_home(), drawn)
	pose.at += Vector3(sin(_clock * 47.0), cos(_clock * 39.0), 0.0) * TREMBLE * drawn * drawn
	return pose


# `ago` 0..1: how far back toward last frame's leftovers.
func _carried(raw: HandPose, ago := 0.0) -> HandPose:
	var pose := HandPose.new()
	pose.at = raw.at + _left_at.value.lerp(_was_left_at, ago)
	pose.turn = (HandSway._turn(_left_turn.value.lerp(_was_left_turn, ago)) * raw.turn).normalized()
	return pose


func _calm() -> float:
	return 0.85 if _move in [Move.STAB, Move.HEAVY, Move.THROW] else _windup.amount * 0.6


func _draw(delta: float) -> void:
	var calm := _calm()
	_arm.draw(sway.on(_out, calm))
	if _move == Move.TOSS and _model:
		_model.transform = _tossed()
	_smear.tick(delta)
	var smearing := _clip != null and _has_bat and _model and _time > _clip.smear_from and _time < _clip.smear_to
	if smearing and _move in [Move.STAB, Move.HEAVY]:
		for i in range(SMEAR_STEPS - 1, -1, -1):
			var ago := minf(delta, _time) * i / SMEAR_STEPS
			if _time - ago < _clip.smear_from:
				continue
			var pose := sway.on(_carried(_clip.at(_time - ago), float(i) / SMEAR_STEPS), calm)
			var held := Transform3D(Basis(pose.turn) * HandArm.SIZE, pose.at)
			_smear.mark(ago, held * SMEAR_INNER, held * SMEAR_OUTER)
	_smear.draw()
	_was_left_at = _left_at.value
	_was_left_turn = _left_turn.value


# The tossed bat's place in the hand's own frame: up and down on its own arc while it
# turns once (seen from the left: down, forward, up) about its middle.
func _tossed() -> Transform3D:
	var air := clampf((_time - TOSS_FROM) / (TOSS_UNTIL - TOSS_FROM), 0.0, 1.0)
	if air <= 0.0 or air >= 1.0:
		return Transform3D.IDENTITY
	var let_go := _clip.at(TOSS_FROM)
	var caught := _clip.at(TOSS_UNTIL)
	var turn := Quaternion(Vector3.RIGHT, TAU * air) * let_go.turn.slerp(caught.turn, air)
	var pivot := let_go.transform() * (TOSS_PIVOT * HandArm.SIZE)
	pivot = pivot.lerp(caught.transform() * (TOSS_PIVOT * HandArm.SIZE), air)
	pivot += Vector3.UP * _toss_height(air)
	var grip := pivot - turn * (TOSS_PIVOT * HandArm.SIZE)
	var hand := _clip.at(_time)
	var back := hand.turn.inverse()
	return Transform3D(Basis(back * turn), back * (grip - hand.at) / HandArm.SIZE)


static func _toss_height(air: float) -> float:
	if air < TOSS_APEX:
		var up := 1.0 - air / TOSS_APEX
		return TOSS_HEIGHT * (1.0 - up * up)
	return TOSS_HEIGHT * (1.0 - pow((air - TOSS_APEX) / (1.0 - TOSS_APEX), TOSS_FALL_POWER))


# The turn from `a` to `b` the short way, as an axis scaled by its angle.
static func _turn_between(a: Quaternion, b: Quaternion) -> Vector3:
	var turn := (b * a.inverse()).normalized()
	if turn.w < 0.0:
		turn = -turn
	var angle := turn.get_angle()
	return turn.get_axis() * angle if angle > 0.00001 else Vector3.ZERO
