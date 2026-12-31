class_name HandSway
extends RefCounted

## What keeps the first-person arm alive between and on top of its moves: it trails the
## view as you look round, swings with your steps, floats in the air, gives on landing,
## leans into a slide, shakes when you are hit, and breathes. Only the arm moves, never
## the view. Read from the player, changes nothing in it. Owning peer only.

## A foot comes down in a run: the hand is at its lowest. This player's step sound.
signal stepped

## Everything turns about a point near the shoulder.
const PIVOT := Vector3(0.3, -0.42, -0.15)
## Radians the arm trails for each radian a second of looking, and at most.
const LOOK_TRAIL := 0.016
const LOOK_MOST := 0.085
const LOOK_ROLL := 0.5
## The tip of what is held trails a little later than the hand.
const TIP_TRAIL := 0.02
const TIP_MOST := 0.13
## Metres run for one whole swing of the arm (two steps).
const STRIDE := 1.98
## Metres until the first step from standing.
const FIRST_STEP := 0.25
## With less of a swing than this left, the steps can start afresh unseen.
const AT_REST := 0.08
const BOB := Vector3(0.026, 0.016, 0.012)
const BOB_ROLL := 0.095
const BOB_NOD := 0.055
## In a run the hand is carried lower, the bat tipped in.
const RUN_SHIFT := Vector3(-0.008, -0.016, 0.012)
const RUN_TURN := Vector3(-0.05, 0.0, 0.1)
## Setting off and stopping: the arm is left behind (metres and radians per m/s).
const GAIN_SHIFT := 0.017
const GAIN_TURN := 0.06
const GAIN_RATE := 9.0
## Pulled up short from a run: the hand goes on ahead, its tip a little later.
const STOP_FROM := 0.6
const STOP_TO := 0.25
const STOP_SHIFT := Vector3(0.0, -0.018, -0.042)
const STOP_TURN := Vector3(-0.1, 0.0, 0.0)
const STOP_TIP := 0.28
const LEAN := 0.0045
const AIR_FLOAT := 0.0065
const AIR_MOST := 0.035
## What is held tips back in a fall (radians per m/s) and nods on landing.
const FALL_TIP := 0.05
const FALL_TIP_MOST := 0.17
const LAND_TIP := 9.0
const JUMP_TIP := 0.17
const JUMP_DIP := 0.028
const LAND_DIP := 0.0105
const LAND_MOST := 0.065
const SLIDE_TILT := 0.55
const SLIDE_SHIFT := Vector3(-0.03, -0.03, 0.05)
const SLIDE_SHAKE := 0.0025
const BREATH := 0.0045
const BREATH_RATE := 1.5
const STEP_MOST := 0.05
## Slower than this share of a run, no step counts.
const STEP_HEARD := 0.3
## A hit taken throws the arm this far (metres) and turns it this much, a heavy one more.
const HIT_SHIFT := 0.06
const HIT_TURN := 0.3
const HIT_HEAVY := 1.7
## Of that turn, how much may tip the fist up or down: more, and it hangs from the wrist.
const HIT_NOD := 0.35
## What is held is whipped after the hand by this much.
const HIT_TIP := 0.42

## How much of the moving about is shown (the weapon bob setting): 1 is all of it, at 0 the
## hand stays put while you stand, walk, jump, fall and land. Looking round, slides, swings
## and hits taken are not part of it.
static var bob := 1.0

var _player: Player
var _look := AnimSpring.new(20.0, 0.8)
var _tip := AnimSpring.new(15.0, 0.55)
var _shift := AnimSpring.new(17.0, 0.6)
var _lean := AnimSpring.new(11.0, 0.75)
var _slide := AnimSpring.new(16.0, 0.65)
## Knocks: hits given and taken, landings, presses.
var _knock := AnimSpring.new(24.0, 0.45)
var _knock_turn := AnimSpring.new(22.0, 0.42)
var _gain := AnimSpring.new(15.0, 0.5)
var _trail := Vector3.ZERO
var _last_look := Vector2.ZERO
var _steps := 0.0
var _striding := false
var _bob := 0.0
var _clock := 0.0
var _was_on_floor := true
var _fast := false
var _fall := 0.0
var _started := false
var _stun := 0.0
## What the last `on` did to its pose: all of it carried, then what is held turned about the hand.
var _carried := Transform3D.IDENTITY
var _tipped := Quaternion.IDENTITY


func _init(player: Player) -> void:
	_player = player


## A knock: about how far (metres, view axes) and how much turn (radians) at its most.
func knock(shift: Vector3, turning: Vector3) -> void:
	_knock.kick(shift)
	_knock_turn.kick(turning)


func tick(delta: float) -> void:
	_clock += delta
	if _player == null or _player.movement == null or delta <= 0.0:
		return
	_tick_look(delta)
	var velocity := _player.global_basis.inverse() * _player.velocity
	if _player.stun_left > _stun:
		_take_hit(velocity.normalized())
	_stun = _player.stun_left
	var on_floor := _player.movement.on_floor()
	var sliding := _player.movement.slide.active
	var speed := _player.movement.measured_speed
	var stepping := clampf(speed / PlayerMovement.SPEED, 0.0, 1.2) if on_floor and not sliding else 0.0
	if stepping > 0.0 and not _striding:
		_start_steps(not _was_on_floor)
	_striding = stepping > 0.0 or (_striding and _bob > AT_REST)
	_bob = lerpf(_bob, stepping, 1.0 - exp(-12.0 * delta))
	if _fast and on_floor and not sliding and stepping < STOP_TO:
		knock(STOP_SHIFT * bob, STOP_TURN * bob)
		_tip.kick(Vector3(-STOP_TIP * bob, 0.0, 0.0))
	_fast = on_floor and stepping > (STOP_TO if _fast else STOP_FROM)
	var foot := floorf(_steps / PI)
	_steps = fmod(_steps + minf(speed * delta / STRIDE, STEP_MOST) * TAU, TAU)
	if floorf(_steps / PI) != foot and stepping > STEP_HEARD:
		stepped.emit()
	_lean.tick(Vector3(velocity.z * 0.5, 0.0, -velocity.x) * LEAN * bob, delta)
	_trail = _trail.lerp(velocity, 1.0 - exp(-GAIN_RATE * delta))
	var gain := velocity - _trail
	_gain.tick(Vector3(gain.x, 0.0, gain.z) * bob, delta)
	_slide.tick(Vector3.RIGHT if sliding else Vector3.ZERO, delta)
	if on_floor != _was_on_floor:
		if on_floor:
			var give := minf(-_fall * LAND_DIP, LAND_MOST) * bob
			knock(Vector3(0.0, -give, give * 0.3), Vector3(-give * 1.6, 0.0, give * 0.8))
			_tip.kick(Vector3(-give * LAND_TIP, 0.0, 0.0))
		elif velocity.y > 0.0:
			knock(Vector3(0.0, -JUMP_DIP * bob, 0.0), Vector3(-0.03 * bob, 0.0, 0.0))
			_tip.kick(Vector3(-JUMP_TIP * bob, 0.0, 0.0))
	_was_on_floor = on_floor
	_fall = minf(velocity.y, 0.0) if not on_floor else 0.0
	var float_up := 0.0 if on_floor else clampf(-velocity.y * AIR_FLOAT, -AIR_MOST, AIR_MOST)
	_shift.tick(Vector3(0.0, float_up * bob, 0.0), delta)
	_knock.tick(Vector3.ZERO, delta)
	_knock_turn.tick(Vector3.ZERO, delta)


# From standing, a foot comes down soon; a landing is a step itself.
func _start_steps(landing: bool) -> void:
	_steps = 0.0 if landing else PI * (1.0 - FIRST_STEP / (STRIDE * 0.5))


# Thrown against the way the hit sends the body: the arm is left behind.
func _take_hit(way: Vector3) -> void:
	var hard := HIT_HEAVY if _player.stun_heavy else 1.0
	knock(
		-way * HIT_SHIFT * hard + Vector3(0.0, -0.02, 0.0),
		Vector3(-way.z * HIT_NOD, way.x * 0.5, way.x) * HIT_TURN * hard
	)
	_tip.kick(Vector3(-way.z, 0.0, way.x) * HIT_TIP * hard)


## The pose with all of it on top. `calm` 0..1 quiets the steps and breath (in a swing).
func on(pose: HandPose, calm: float) -> HandPose:
	var loose := (1.0 - calm) * bob
	var side := sin(_steps)
	var steps := Vector3(side * BOB.x, -cos(_steps * 2.0) * BOB.y, side * side * BOB.z) * _bob * loose
	var breath := Vector3(cos(_clock * BREATH_RATE * 0.5) * 0.5, sin(_clock * BREATH_RATE), 0.0) * BREATH * loose
	var slid := _slide.value.x
	var gain := _gain.value
	var run := _bob * loose
	var turning := Vector3(
		_look.value.x + _knock_turn.value.x + _lean.value.x - gain.z * GAIN_TURN,
		_look.value.y + _knock_turn.value.y,
		_look.value.y * LOOK_ROLL + _knock_turn.value.z + _lean.value.z * 3.0 + slid * SLIDE_TILT + gain.x * GAIN_TURN
	)
	turning += RUN_TURN * run
	var shift := steps + breath + _shift.value + _knock.value + SLIDE_SHIFT * slid
	shift += RUN_SHIFT * run - gain * GAIN_SHIFT
	shift += Vector3(sin(_clock * 71.0), cos(_clock * 59.0), 0.0) * SLIDE_SHAKE * slid
	var whole := _turn(turning)
	_carried = Transform3D(Basis(whole), PIVOT - whole * PIVOT + shift)
	var out := pose.swung(whole, PIVOT, shift)
	# What is held rolls a little later than the hand steps, and breathes after it.
	var nod := cos(_clock * BREATH_RATE - 0.7) * BREATH * 3.0 * loose + cos(_steps * 2.0 - 1.3) * BOB_NOD * run
	var late := Vector3(nod, 0.0, sin(_steps - 0.8) * BOB_ROLL * run)
	_tipped = _turn(_tip.value * lerpf(1.0, 0.3, calm) + late)
	return out.swung(_tipped, out.at, Vector3.ZERO)


## Has `smear` go along with the hand as it was last put by `on`.
func carry(smear: BatSmear) -> void:
	smear.carried = _carried
	smear.tipped = Basis(_tipped)


func _tick_look(delta: float) -> void:
	var look := Vector2(_player.camera.rotation.x, _player.rotation.y)
	if not _started:
		_last_look = look
		_started = true
	var rate := Vector2(look.x - _last_look.x, angle_difference(_last_look.y, look.y)) / delta
	_last_look = look
	var trail := Vector3(-rate.x, -rate.y, 0.0)
	_look.tick((trail * LOOK_TRAIL).limit_length(LOOK_MOST), delta)
	var falling := clampf(-_fall * FALL_TIP, 0.0, FALL_TIP_MOST) * bob
	_tip.tick((trail * TIP_TRAIL).limit_length(TIP_MOST) + Vector3(falling, 0.0, 0.0), delta)


static func _turn(turning: Vector3) -> Quaternion:
	var angle := turning.length()
	return Quaternion(turning / angle, angle) if angle > 0.00001 else Quaternion.IDENTITY
