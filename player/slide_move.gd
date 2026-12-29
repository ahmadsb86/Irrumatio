class_name SlideMove
extends RefCounted

## The slide bought in the shop: KEY on the ground, while running, dashes
## DISTANCE metres the way the player runs. One press uses up one slide, then COOLDOWN.
## Used by PlayerMovement (owning peer only); never networks. The server hands
## it out (PlayerShopNet) and shares only the position it leads to.

const KEY := KEY_CTRL
const SPEED := 10.0
const DISTANCE := 2.5
const TIME := DISTANCE / SPEED
## Seconds from the end of a slide until the next one can start.
const COOLDOWN := 2.0
## A press this long (seconds) before landing, or before it is ready, still counts.
const PRESS_BUFFER := 0.15

## Slides to go this life: bought ones, handed out at a spawn.
var left := 0
var active := false
var direction := Vector3.ZERO
var _time_left := 0.0
var _cooldown := 0.0
var _was_down := false
var _pressed_left := 0.0


## Call every physics tick. True on the tick a slide starts.
func tick(delta: float, key_down: bool, on_floor: bool, move_dir: Vector3) -> bool:
	if active:
		_time_left -= delta
		if _time_left <= 0.0 or not on_floor:
			stop()
	else:
		_cooldown = maxf(_cooldown - delta, 0.0)
	_pressed_left = PRESS_BUFFER if key_down and not _was_down else maxf(_pressed_left - delta, 0.0)
	_was_down = key_down
	if left <= 0 or not on_floor or _pressed_left <= 0.0 or active or _cooldown > 0.0 or move_dir == Vector3.ZERO:
		return false
	active = true
	left -= 1
	_pressed_left = 0.0
	_time_left = TIME
	_cooldown = COOLDOWN
	direction = move_dir
	return true


func stop() -> void:
	active = false


## A new life: ready at once.
func reset() -> void:
	active = false
	_cooldown = 0.0


## 0 right after a slide, 1 when the next is ready.
func readiness() -> float:
	return 1.0 - _cooldown / COOLDOWN
