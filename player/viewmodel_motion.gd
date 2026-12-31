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
## Visual only; `made` tells PlayerAnimation, which shows it to the others. Owning peer only; never sends RPCs.

## The hand began a move that others see too.
signal made(move: BodyMotion.Move)

enum Move { REST, STAB, HEAVY, THROW, RISE, TOSS, LOWER, SMALL }

## Seconds the hand takes out of sight to swap things, and to bring the new one up.
const LOWER_TIME := 0.05
const RISE_TIME := 0.34
## A throw's follow-through this long is seen before the next thing comes up.
const THROW_SHOWN := 0.22
## How fast the last move's leftovers fade: into a swing, and otherwise (radians a second).
const CARRY_SWING := 75.0
## A heavy one is wound up almost at once: all the way back within two frames.
const CARRY_HEAVY := 150.0
const CARRY_SOFT := 24.0
## Seconds a swing sticks where it hits.
const STOP_LIGHT := 0.035
const STOP_HEAVY := 0.07
## The slowest frame drawn as one step.
const LONGEST_STEP := 1.0 / 30.0
const SMEAR_STEPS := 4
## Where on the bat the smear starts and ends (its own metres).
const SMEAR_INNER := Vector3(0.0, 0.3, 0.0)
const SMEAR_OUTER := Vector3(0.0, 0.78, 0.0)
## A heavy swing's smear is at least this thick (view metres), even seen from its edge.
const SMEAR_THICK := 0.05
const TREMBLE := 0.003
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
var _stop_left := 0.0
var _stopped := 0.0
var _contact := 0.0
var _hits := false
## A throw is being held back.
var _drawing := false
## The hand before its sway, last frame, and how fast it went.
var _out: HandPose
var _speed := Vector3.ZERO
var _spin := Vector3.ZERO
## What is left of the move before.
var _left := HandCarry.new()
var _clock := 0.0
var _turning := HandSpin.new()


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
	var clip := HandMoves.stab(_home()) if _has_bat else HandMoves.punch(_home())
	_strike(Move.STAB, clip, HandMoves.LIGHT_CONTACT, STOP_LIGHT)
	made.emit(BodyMotion.Move.LIGHT)


func play_heavy() -> void:
	_swap()
	var clip := HandMoves.cut(_home()) if _has_bat else HandMoves.haymaker(_home())
	_strike(Move.HEAVY, clip, HandMoves.HEAVY_CONTACT, STOP_HEAVY)
	made.emit(BodyMotion.Move.HEAVY)


## What was held has just left the hand.
func play_throw() -> void:
	_swap()
	if _model:
		_model.visible = false
	_start(Move.THROW, HandMoves.throw(_home()), CARRY_SWING)
	_drawing = false
	made.emit(BodyMotion.Move.THROW)


func play_drop() -> void:
	_start(Move.SMALL, HandMoves.drop(_home()), CARRY_SWING)
	made.emit(BodyMotion.Move.PLACE)


## The arm stays as it is; only what it holds goes round.
func play_place() -> void:
	_turning.start()
	made.emit(BodyMotion.Move.PLACE)


## A piece was asked for. Building right as the tool comes out, that move is enough here.
func play_build() -> void:
	if is_equipping():
		made.emit(BodyMotion.Move.PLACE)
	else:
		play_place()


func is_equipping() -> bool:
	return _move in [Move.LOWER, Move.RISE, Move.TOSS]


func is_stabbing() -> bool:
	return _move == Move.STAB


func is_throwing() -> bool:
	return _move == Move.THROW


## Call once per rendered frame.
func tick(delta: float) -> void:
	var drawing := _windup.amount > 0.0
	if drawing != _drawing and _move != Move.THROW:
		_drawing = drawing
		made.emit(BodyMotion.Move.DRAW if drawing else BodyMotion.Move.NONE)
	var left := delta
	while left > 0.0:
		var step := minf(left, LONGEST_STEP)
		_step(step)
		left -= step
	_draw(delta)


func _step(delta: float) -> void:
	_clock += delta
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
	_left.tick(delta)
	var before := _out
	_out = _left.onto(_raw(_time))
	_speed = (_out.at - before.at) / delta
	_spin = HandCarry.turn_between(before.turn, _out.turn) / delta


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
	_start(move, clip, CARRY_HEAVY if move == Move.HEAVY else CARRY_SWING)
	_contact = contact
	_smear.thick = SMEAR_THICK if move == Move.HEAVY else 0.0
	_stopped = stop
	_stop_left = stop
	_hits = _player != null and _player.is_inside_tree() and _reaches_something()


func _reaches_something() -> bool:
	return MeleeHitArea.find_target(_player) != null or MeleeHitArea.find_piece_cell(_player) != null


# Starts a move, or the rest, from however the hand is now.
func _start(move: Move, clip: HandClip, fade: float) -> void:
	if _model and _move in [Move.TOSS, Move.RISE]:
		_model.transform = Transform3D.IDENTITY
	_move = move
	_clip = clip
	_time = 0.0
	_hits = false
	var raw := _raw(0.0)
	var soon := _raw(LONGEST_STEP * 0.25)
	_left.start(_out, _speed, _spin, raw, soon, LONGEST_STEP * 0.25, fade)
	if fade >= CARRY_SWING:
		_left.stand_still()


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
	_turning.stop()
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


func _calm() -> float:
	return 0.85 if _move in [Move.STAB, Move.HEAVY, Move.THROW] else _windup.amount * 0.6


func _draw(delta: float) -> void:
	var calm := _calm()
	_arm.draw(sway.on(_out, calm))
	sway.carry(_smear)
	if _move == Move.TOSS and _model:
		_model.transform = HandToss.at(_clip, _time)
	elif _move == Move.RISE and _model:
		_model.transform = HandToss.flourish(_item, _time / _clip.length)
	elif _model:
		_turning.turn(_model, delta)
	_smear.tick(delta)
	var smearing := _clip != null and _has_bat and _model and _time > _clip.smear_from and _time < _clip.smear_to
	if smearing and _move in [Move.STAB, Move.HEAVY]:
		for i in range(SMEAR_STEPS - 1, -1, -1):
			var ago := minf(delta, _time) * i / SMEAR_STEPS
			if _time - ago < _clip.smear_from:
				continue
			var pose := _left.onto(_clip.at(_time - ago), float(i) / SMEAR_STEPS)
			var held := Transform3D(Basis(pose.held()) * HandArm.SIZE, pose.at)
			_smear.mark(ago, held * SMEAR_INNER, held * SMEAR_OUTER, pose.at)
	_smear.draw()
	_left.drawn()
