class_name BodyWeight
extends RefCounted

## What mass does to another player's body: it leans into speed, squashes on landing,
## its head and arms lag behind, and a hit throws it back. All on springs, laid over the
## pose by BodyMotion. Visual only, never sends RPCs.

const PART := BodyPose.Part
## Lean (radians) for each unit a second, and for each it is gaining.
const LEAN := 0.02
const LEAN_GAIN := 0.1
## Running backward the body still leans over its toes, by this share.
const LEAN_BACKWARD := -0.6
## Dropping from a run to less than this (units a second) is a stop: the knees give.
const STOP_FROM := 4.0
const STOP_TO := 1.5
const STOP_DIP := 0.055
const LEAN_MOST := 0.5
const SQUASH_LAND := 0.055
const SQUASH_MOST := 0.24
const DIP_LEAST := 0.1
const DIP_LAND := 0.045
const DIP_MOST := 0.24
const STRETCH_JUMP := 0.13
## How a look up or down is shared out, and how much a look down moves the hand aside.
const LOOK_HEAD := 0.65
const LOOK_BACK := 0.28
const LOOK_HIPS := 0.07
const LOOK_HAND := Vector3(-0.1, -0.12, 0.0)
const RISE_LEAN := 0.22
const TRAIL_RATE := 6.0
## On a ramp starting and stopping lean this much less.
const SLOPE_CALM := 0.6

## How far up the player looks (radians).
var look := 0.0
## 0..1, how steep the ground is: on a ramp the knees are bent already.
var slope := 0.0
var _player: Player
var _clock := 0.0
var _fast := false
var _look := AnimSpring.new(24.0, 0.75)
## The velocity, following slowly: how far ahead the real one is shows what changes.
var _trail := Vector3.ZERO
var _yaw := 0.0
var _lean := AnimSpring.new(13.0, 0.6)
var _squash := AnimSpring.new(27.0, 0.42)
var _dip := AnimSpring.new(20.0, 0.6)
var _head := AnimSpring.new(15.0, 0.45)
var _arms := AnimSpring.new(14.0, 0.5)
var _hurt := AnimSpring.new(19.0, 0.38)


func _init(player: Player) -> void:
	_player = player


## Nothing from before counts; the body pops up a little as it appears.
func start() -> void:
	_trail = Vector3.ZERO
	_yaw = _player.rotation.y
	for spring: AnimSpring in [_look, _lean, _squash, _dip, _head, _arms, _hurt]:
		spring.stop()
	_squash.kick(Vector3(0.12, 0.0, 0.0))


## Up out of a slide, chest first.
func rise() -> void:
	_lean.kick(Vector3(RISE_LEAN, 0.0, 0.0))


func jump() -> void:
	_squash.kick(Vector3(STRETCH_JUMP, 0.0, 0.0))
	_arms.kick(Vector3(0.0, -0.1, 0.0))


## Landed, falling at `speed` (metres a second).
func land(speed: float) -> void:
	_squash.kick(Vector3(-minf(speed * SQUASH_LAND, SQUASH_MOST), 0.0, 0.0))
	_dip.kick(Vector3(0.0, -minf(DIP_LEAST + speed * DIP_LAND, DIP_MOST), 0.0))


## What mass does to a body: it leans into speed, and loose ends lag behind.
func add(pose: BodyPose, velocity: Vector3, air: float, slide: float, delta: float) -> void:
	_clock += delta
	_trail = _trail.lerp(velocity, 1.0 - exp(-TRAIL_RATE * delta))
	var gain := velocity - _trail
	var push := Vector3(velocity.x, 0.0, velocity.z) * LEAN * (1.0 - air) * (1.0 - slide)
	if push.z < 0.0:
		push.z *= LEAN_BACKWARD
	push += Vector3(gain.x, 0.0, gain.z) * LEAN_GAIN * (1.0 - slide) * (1.0 - SLOPE_CALM * slope)
	push = push.limit_length(LEAN_MOST)
	var speed := Vector2(velocity.x, velocity.z).length()
	if _fast and speed < STOP_TO:
		_dip.kick(Vector3(0.0, -STOP_DIP * (1.0 - slope), 0.0))
	_fast = speed > (STOP_TO if _fast else STOP_FROM)
	var seen := _look.tick(Vector3(look, 0.0, 0.0), delta).x
	var turn := angle_difference(_yaw, _player.rotation.y) / delta
	_yaw = _player.rotation.y
	_lean.tick(Vector3(push.z, 0.0, -push.x), delta)
	_squash.tick(Vector3.ZERO, delta)
	_dip.tick(Vector3.ZERO, delta)
	var hurt := _hurt.tick(Vector3.ZERO, delta)
	var lag := (gain * -0.018).limit_length(0.14)
	_arms.tick(lag, delta)
	_head.tick(Vector3(-gain.z * 0.025 + gain.y * 0.014, clampf(-turn * 0.03, -0.35, 0.35), gain.x * 0.025), delta)
	var p := pose.parts
	# Leaning turns the whole body about its feet.
	var tilt := _lean.value
	p[PART.HIPS] += Vector3(-tilt.z, 0.0, tilt.x) * 0.35 + _dip.value
	p[PART.HIPS_TURN] += tilt * 0.5 + hurt * 0.25 + Vector3(-seen * LOOK_HIPS, 0.0, 0.0)
	p[PART.SPINE_TURN] += tilt * 0.3 + hurt * 0.4 + Vector3(-seen * LOOK_BACK * 0.5, _head.value.y * 0.3, 0.0)
	p[PART.CHEST_TURN] += tilt * 0.2 + hurt * 0.45 + Vector3(-seen * LOOK_BACK * 0.5, _head.value.y * 0.3, 0.0)
	p[PART.HEAD_TURN] += _head.value + hurt * 0.35 + Vector3(-seen * LOOK_HEAD, 0.0, 0.0)
	var loose := Vector3(_arms.value.x, _arms.value.y, _arms.value.z)
	p[PART.HAND_L] += loose + Vector3(absf(hurt.x) * 0.25, hurt.x * -0.3, hurt.x * 0.2)
	p[PART.HAND_R] += loose * 0.7 + Vector3(-absf(hurt.x) * 0.25, hurt.x * -0.3, hurt.x * 0.2)
	p[PART.HAND_R] += LOOK_HAND * maxf(-seen, 0.0)
	if _player.is_stunned():
		var daze := minf(_player.stun_left * 4.0, 1.0) * (1.0 if _player.stun_heavy else 0.4)
		p[PART.HEAD_TURN] += Vector3(0.2 + sin(_clock * 13.0) * 0.16, 0.0, cos(_clock * 13.0) * 0.2) * daze
		p[PART.CHEST_TURN] += Vector3(0.18, 0.0, cos(_clock * 13.0 - 0.8) * 0.08) * daze
		p[PART.HAND_L] += Vector3(0.04, -0.16, 0.0) * daze
		p[PART.HAND_R] += Vector3(-0.04, -0.12, 0.0) * daze
	pose.parts = p


## Thrown back from whoever is nearest: the push itself arrives a little later.
func take_hit(place: Transform3D) -> void:
	var from := place.basis.inverse() * _from_rival()
	from.y = 0.0
	from = from.normalized() if from.length() > 0.01 else Vector3.BACK
	var hard := 0.62 if _player.stun_heavy else 0.36
	_hurt.kick(Vector3(-from.z, from.x * 0.5 + (0.6 if _player.stun_heavy else 0.2), from.x) * hard)
	# The heavy head and the arms are left behind, then whip after the chest.
	_head.kick(Vector3(from.z, 0.0, -from.x) * hard * 0.9)
	_arms.kick((from * 0.14 + Vector3.UP * 0.08) * hard / 0.36)
	_squash.kick(Vector3(-0.1 * hard / 0.36, 0.0, 0.0))
	_dip.kick(Vector3(-from.x, -0.5, -from.z) * 0.12)


func squash() -> Transform3D:
	var tall := clampf(1.0 + _squash.value.x, 0.6, 1.4)
	var wide := 1.0 / sqrt(tall)
	return Transform3D(Basis.from_scale(Vector3(wide, tall, wide)), Vector3.ZERO)


## The way a knockout sends the body: off from the nearest opponent.
func knocked_away() -> Vector3:
	var from := _from_rival()
	return from.normalized() * -BodyFall.AWAY_MOST if from != Vector3.ZERO else _player.sync_velocity


# From this player to its nearest opponent; zero without one.
func _from_rival() -> Vector3:
	var from := Vector3.ZERO
	for node: Node in _player.get_parent().get_children():
		var rival := node as Player
		if not rival or rival == _player or MeleeHitArea.is_teammate(rival, _player):
			continue
		var gap := rival.global_position - _player.global_position
		if from == Vector3.ZERO or gap.length() < from.length():
			from = gap
	return from
