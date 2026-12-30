class_name CameraMoves
extends RefCounted

## How far the picture is knocked about, and by what: landings, slides, hits given and
## taken, blasts. Only shifts of a few centimetres (the player is 0.6 m tall) and a tilt
## of a few degrees about the line of sight, so what the crosshair looks along never
## turns. Used by FeelCamera, on the owning peer only; it knows nothing of the game.
##
## Offsets are in the eye's own axes: x right, y up, z back. Tilts are in radians,
## positive tips the head to the left.

## Seconds from a knock to its height, and from a landing to its lowest point.
const KNOCK_PEAK := 0.022
const LAND_PEAK := 0.045
## A landing sinks the view this much (metres) for each m/s of the fall, at most LAND_MOST.
## A hop lands at 4 m/s.
const LAND_DIP := 0.003
const LAND_MOST := 0.035
## Slower than this (a step down) is no landing.
const LAND_FROM := 2.0
## A fall faster than this also shakes, by this much for each m/s more.
const LAND_HARD := 6.0
const LAND_SHAKE := 0.07
## The view goes down this much for a slide, and how fast it gets there and back (a second).
const SLIDE_DIP := 0.04
const SLIDE_IN := 28.0
const SLIDE_OUT := 11.0
## On a wall the head leans away from it by this much, and how fast it gets there and back
## (a second): nine tenths of the way in 0.06 s, so grabbing a wall is felt at once.
const WALL_LEAN := deg_to_rad(13.0)
const WALL_IN := 38.0
const WALL_OUT := 24.0
## Hits given: forward (metres), tilt, shake and how long it sticks, light and heavy.
const GIVE_PUSH: Array[float] = [0.006, 0.012]
const GIVE_TILT: Array[float] = [deg_to_rad(0.4), deg_to_rad(1.0)]
const GIVE_SHAKE: Array[float] = [0.2, 0.4]
const GIVE_STICK: Array[float] = [0.035, 0.07]
## A hit on a build is worth this much of one on a player.
const BUILD_SHARE := 0.5
## The whiplash of every heavy swing, hit or not: the head is pulled back with the arm, then
## snaps past the middle as the swing goes through. Tilts, and metres to the side.
const LASH_PEAK := 0.035
const LASH_BACK := deg_to_rad(1.3)
const LASH_THROUGH := deg_to_rad(2.6)
const LASH_SIDE := 0.014
## Knocking somebody out.
const KO_TILT := deg_to_rad(1.2)
const KO_SHAKE := 0.55
const KO_STICK := 0.09
## Hits taken: away from the blow (metres), tilt, shake, light and heavy.
const TAKE_PUSH: Array[float] = [0.018, 0.028]
const TAKE_TILT: Array[float] = [deg_to_rad(1.8), deg_to_rad(2.8)]
const TAKE_SHAKE: Array[float] = [0.5, 0.7]
const TAKE_STICK: Array[float] = [0.025, 0.045]
const BLAST_SHAKE := 0.75
const BLAST_DIP := 0.022
## Shake: 1 is the most there can be. Its strength is the square, so little ones stay
## little, and it runs out at SHAKE_FADE a second.
const SHAKE_FADE := 2.4
const SHAKE_SHIFT := 0.012
const SHAKE_TILT := deg_to_rad(1.5)
## How quickly it wavers (radians a second), one for each way it goes.
const SHAKE_RATES := Vector3(83.0, 71.0, 59.0)
## The whole of it never goes further than this: right and left, down, up, forward, back.
const SIDE_MOST := 0.03
const DOWN_MOST := 0.055
const UP_MOST := 0.012
## Any further and a wall in front of the nose would be cut open.
const FORWARD_MOST := 0.012
const BACK_MOST := 0.04
const TILT_MOST := deg_to_rad(4.0)

var offset := Vector3.ZERO
var tilt := 0.0
var _knock := FeelSpring.new(KNOCK_PEAK)
## Its z is the tilt.
var _turn := FeelSpring.new(KNOCK_PEAK)
var _land := FeelSpring.new(LAND_PEAK)
## Its x is the shift to the side, its z the tilt.
var _lash := FeelSpring.new(LASH_PEAK)
var _slide := 0.0
var _lean := 0.0
var _shake := 0.0
var _clock := 0.0


## Touched the ground, falling at `speed` m/s.
func land(speed: float) -> void:
	if speed < LAND_FROM:
		return
	_land.kick(Vector3.DOWN * minf(speed * LAND_DIP, LAND_MOST))
	shake((speed - LAND_HARD) * LAND_SHAKE)


## A swing met a player, or a build.
func give_hit(heavy: bool, on_player: bool) -> void:
	var share := 1.0 if on_player else BUILD_SHARE
	var i := int(heavy)
	_knock.kick(Vector3.FORWARD * GIVE_PUSH[i] * share, GIVE_STICK[i] * share)
	_turn.kick(Vector3.BACK * GIVE_TILT[i] * share, GIVE_STICK[i] * share)
	shake(GIVE_SHAKE[i] * share)


## A heavy swing is drawn back.
func wind_up() -> void:
	_lash.kick(Vector3(-LASH_SIDE * 0.5, 0.0, -LASH_BACK))


## A heavy swing goes through.
func lash() -> void:
	_lash.kick(Vector3(LASH_SIDE, 0.0, LASH_THROUGH))


func knock_out() -> void:
	_turn.kick(Vector3.BACK * KO_TILT, KO_STICK)
	shake(KO_SHAKE)


## Hit from the direction `from`, in the eye's own axes.
func take_hit(heavy: bool, from: Vector3) -> void:
	var i := int(heavy)
	var away := -Vector3(from.x, 0.0, from.z).normalized()
	_knock.kick(away * TAKE_PUSH[i], TAKE_STICK[i])
	_turn.kick(Vector3.BACK * -away.x * TAKE_TILT[i], TAKE_STICK[i])
	shake(TAKE_SHAKE[i])


## Thrown by an impulse grenade.
func blast() -> void:
	_land.kick(Vector3.DOWN * BLAST_DIP)
	shake(BLAST_SHAKE)


## Adds to the shake; two at once are hardly more than the bigger one.
func shake(amount: float) -> void:
	if amount > 0.0:
		_shake = minf(maxf(_shake, amount) + 0.25 * minf(_shake, amount), 1.0)


## `wall_side`: which side a wall holds the player from, 1 right, -1 left, 0 none.
func tick(delta: float, sliding: bool, wall_side := 0.0) -> void:
	_clock += delta
	_knock.tick(delta)
	_turn.tick(delta)
	_land.tick(delta)
	_lash.tick(delta)
	_shake = maxf(_shake - SHAKE_FADE * delta, 0.0)
	_slide = lerpf(_slide, float(sliding), 1.0 - exp(-(SLIDE_IN if sliding else SLIDE_OUT) * delta))
	_lean = lerpf(_lean, wall_side, 1.0 - exp(-(WALL_IN if wall_side != 0.0 else WALL_OUT) * delta))
	var strength := _shake * _shake
	var at := _knock.value + _land.value + Vector3.DOWN * SLIDE_DIP * _slide
	at.x += _lash.value.x
	at += Vector3(_waver(0), _waver(1), 0.0) * SHAKE_SHIFT * strength
	offset = at.clamp(Vector3(-SIDE_MOST, -DOWN_MOST, -FORWARD_MOST), Vector3(SIDE_MOST, UP_MOST, BACK_MOST))
	tilt = clampf(_turn.value.z + _lash.value.z + _waver(2) * SHAKE_TILT * strength, -TILT_MOST, TILT_MOST)
	tilt += WALL_LEAN * _lean


## At rest at once: a new life, or switched off.
func stop() -> void:
	for spring: FeelSpring in [_knock, _turn, _land, _lash]:
		spring.stop()
	_slide = 0.0
	_lean = 0.0
	_shake = 0.0
	offset = Vector3.ZERO
	tilt = 0.0


# Two waves that don't fit each other: -1..1, never sharp and never a plain hum.
func _waver(way: int) -> float:
	var rate := SHAKE_RATES[way]
	return 0.6 * sin(_clock * rate + way * 2.1) + 0.4 * sin(_clock * rate * 0.57 + way * 4.7)
