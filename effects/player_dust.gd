class_name PlayerDust
extends Node

## The dust a player's feet stir up: landing, jumping off, sliding, and a blue trail
## behind another player an impulse sent flying. Add one to each Player, on every peer;
## it only watches where its player is, so it works the same for the player at this
## screen and for the others, and needs no signals or RPCs. Everything stays at the
## feet, and appears only over a built floor. Purely visual.

const COLOR := Color("#d9cdf0")
const FLIGHT_COLOR := Color("#7fd8ff")
## Feet this close (metres) to a floor's top stand on it.
const STANDS := 0.06
## Falls (m/s) that make the least and the most dust. A plain hop lands at 4.
const SOFT_FALL := 2.0
const HARD_FALL := 9.0
const LAND_PUFFS := Vector2(4, 13)
const LAND_SIZE := Vector2(0.06, 0.15)
const LAND_SPEED := Vector2(1.0, 2.6)
const LAND_LIFE := Vector2(0.24, 0.42)
## The ring the dust starts from: about the player's own width.
const RING := 0.14
const JUMP_PUFFS := 3
const JUMP_RISE := 1.5
## Faster than this on the ground is a slide (running and hopping stay under 4).
const SLIDE_SPEED := 6.0
const SLIDE_EVERY := 0.025
const SLIDE_PUFFS := 3
## Faster than this in the air, without a hit's stun, comes from an impulse.
const FLIGHT_SPEED := 4.0
const FLIGHT_AFTER := 0.06
## The trail starts this far under the player's origin.
const FLIGHT_BELOW := Vector3.DOWN * 0.2
## The body's animation tells when a foot comes down, if it can.
const STEP_SIGNAL := &"stepped"
const STEP_SPEED := 2.0
const STEP_SIZE := 0.05
## Further than this (metres) in one physics step is a teleport or a respawn.
const JUMPED := 0.6

var _player: Player
var _last := Vector3.ZERO
var _standing := true
var _fall := 0.0
var _slide_wait := 0.0
var _fast_for := 0.0
var _trail: ClayTrail
## How it moves over the ground now (m/s).
var _flat := Vector3.ZERO


func _ready() -> void:
	_player = get_parent() as Player
	_last = _player.global_position
	if _player.animation and _player.animation.has_signal(STEP_SIGNAL):
		_player.animation.connect(STEP_SIGNAL, _on_stepped)


func _physics_process(delta: float) -> void:
	var now := _player.global_position
	var way := now - _last
	_last = now
	if _is_away() or way.length() > JUMPED:
		_standing = true  # whatever it does next, it didn't land here
		_fall = 0.0
		_flat = Vector3.ZERO
		_end_flight()
		return
	var speed := way / delta
	var feet := now + Vector3.DOWN * GridBody.FEET_BELOW_ORIGIN
	var gap := ClayBurst.floor_under(get_tree(), feet)
	var on_floor := gap < STANDS
	var standing := on_floor or _on_ramp(feet)
	if standing and not _standing and on_floor and _fall > SOFT_FALL:
		_land(feet + Vector3.DOWN * gap, _fall)
	elif _standing and not standing and speed.y > JUMP_RISE and gap < 0.3:
		_kick_off(feet + Vector3.DOWN * gap, speed)
	_fall = 0.0 if standing else maxf(-speed.y, _fall * 0.9)
	_standing = standing
	_flat = Vector3(speed.x, 0.0, speed.z)
	_tick_slide(on_floor, feet, _flat, delta)
	_tick_flight(not standing, _flat.length(), delta)


# Waiting to respawn: hidden here, or frozen at this screen.
func _is_away() -> bool:
	if _player.presence:
		return _player.presence.is_hidden()
	return _player.movement.respawn_left > 0.0


# In the space a ramp fills. A ramp leaves no dust, but walking off it is no fall either.
func _on_ramp(feet: Vector3) -> bool:
	var world := get_tree().root.get_node_or_null(BuildWorld.NODE_NAME) as BuildWorld
	if world == null:
		return false
	var cell := Vector3(roundf(feet.x), ceilf(feet.y - STANDS), roundf(feet.z))
	return String(world.registry.get(cell, "")).begins_with(PlacementRules.RAMP)


# Low puffs rolling out along the floor, all round, more and wider after a longer fall.
func _land(at: Vector3, fall: float) -> void:
	var hard := clampf(inverse_lerp(SOFT_FALL, HARD_FALL, fall), 0.0, 1.0)
	var count := ClayBurst.share_of(roundi(lerpf(LAND_PUFFS.x, LAND_PUFFS.y, hard)))
	var dust := ClayBurst.of(ClayBurst.Kind.PUFF)
	var turn := randf() * TAU
	for i in count:
		var out := Vector3.RIGHT.rotated(Vector3.UP, turn + (i + randf_range(-0.3, 0.3)) * TAU / count)
		var size := lerpf(LAND_SIZE.x, LAND_SIZE.y, hard) * randf_range(0.7, 1.15)
		var speed := out * lerpf(LAND_SPEED.x, LAND_SPEED.y, hard) * randf_range(0.7, 1.1) + Vector3.UP * 0.15
		var life := lerpf(LAND_LIFE.x, LAND_LIFE.y, hard) * randf_range(0.8, 1.0)
		dust.add(out * RING + Vector3.UP * size * 0.3, speed, Vector3(size, size * 0.75, size), life, COLOR)
	dust.go(_player.get_parent(), at)


# A small kick backwards, against the way of the jump.
func _kick_off(at: Vector3, speed: Vector3) -> void:
	var back := -Vector3(speed.x, 0.0, speed.z).limit_length(1.0)
	var dust := ClayBurst.of(ClayBurst.Kind.PUFF)
	for i in ClayBurst.share_of(JUMP_PUFFS):
		var side := ClayBurst.scattered(0.0) * Vector3(0.6, 0.2, 0.6)
		var size := randf_range(0.05, 0.08)
		dust.add(side * RING + Vector3.UP * size * 0.3, back + side, Vector3.ONE * size, 0.24, COLOR)
	dust.go(_player.get_parent(), at)


# Two small puffs left behind a running foot.
func _on_stepped(at: Vector3) -> void:
	if _is_away() or not _standing or _flat.length() < STEP_SPEED or _flat.length() > SLIDE_SPEED:
		return
	var gap := ClayBurst.floor_under(get_tree(), at + Vector3.UP * STANDS)
	if gap > STANDS * 3.0:
		return
	var dust := ClayBurst.of(ClayBurst.Kind.PUFF)
	for side: float in [-1.0, 1.0]:
		var push := _flat.cross(Vector3.UP).normalized() * side * 0.35 - _flat * 0.12 + Vector3.UP * 0.25
		var size := STEP_SIZE * randf_range(0.7, 1.2)
		dust.add(Vector3.UP * size * 0.3, push, Vector3.ONE * size, 0.22, COLOR)
	dust.go(_player.get_parent(), at + Vector3.UP * (STANDS - gap))


func _tick_slide(on_floor: bool, feet: Vector3, speed: Vector3, delta: float) -> void:
	_slide_wait -= delta
	if not on_floor or speed.length() < SLIDE_SPEED or _slide_wait > 0.0:
		return
	_slide_wait = SLIDE_EVERY
	var ahead := speed.normalized()
	var side := ahead.cross(Vector3.UP)
	var dust := ClayBurst.of(ClayBurst.Kind.PUFF)
	for i in SLIDE_PUFFS:
		var out := side * (1.0 if i % 2 == 0 else -1.0)
		var size := randf_range(0.08, 0.17)
		var push := out * randf_range(0.7, 1.3) + ahead * 0.8 + Vector3.UP * 0.3
		dust.add(out * RING * 0.7 - ahead * 0.1, push, Vector3.ONE * size, randf_range(0.28, 0.42), COLOR)
	dust.go(_player.get_parent(), feet)


# Only behind others: your own would lie across your view when you turn round.
func _tick_flight(airborne: bool, speed: float, delta: float) -> void:
	var fast := speed > FLIGHT_SPEED and not _player.is_stunned() and _player.presence != null
	if not fast:
		_fast_for = 0.0
		_end_flight()
	elif airborne:  # hops carry a flight on, but only the air starts one
		_fast_for += delta
		if _fast_for > FLIGHT_AFTER and _trail == null:
			_trail = ClayTrail.follow(_player, FLIGHT_COLOR, ClayBurst.Kind.PUFF, FLIGHT_BELOW)


func _end_flight() -> void:
	if is_instance_valid(_trail):
		_trail.stop()
	_trail = null
