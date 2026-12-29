class_name FeelCamera
extends Camera3D

## The camera the owning player looks through. The player's own camera (Player.camera)
## stays the true eye: swings, builds, throws and everything else are worked out from
## that one, and nothing here ever moves it. This one follows it and adds what makes
## the game feel physical (CameraMoves), so shake can't move what you hit.
##   - Looking: copied as it is on every frame. Never smoothed, never behind.
##   - Standing: between the last two physics ticks, so running is even on a screen that
##     isn't as fast as the physics. At most one tick (6 ms) behind.
##   - Steps up and down: glided over. A ledge used to snap the view by its whole height.
## Owning peer only; never sends RPCs. PlayerHud makes it and calls follow().

## The player's switch for people whom moving pictures make ill: false stops shakes, tilts and
## dips. Smoothing between ticks and over steps stays, since it makes the view calmer.
static var shake_on := true

## Further than this (metres) in a tick is a teleport or a new life, never glided over.
const JUMP_CUT := 0.3
## Up or down in a tick by more than the ground's slope explains, by this much, is a step.
const STEP_FROM := 0.01
const STEP_MOST := 0.12
## Steepest ground there is: as far up as along, with room for rounding.
const STEEPEST := 1.05
## How fast a step is caught up with (a second).
const STEP_RATE := 22.0
## The lean on a wall is whole unless the player looks nearly straight at it or away.
const WALL_SIDE := 2.0

var moves := CameraMoves.new()
var _player: Player
## Where the body was after the last two ticks.
var _before := Vector3.ZERO
var _now := Vector3.ZERO
## How far (metres) the view is still off after a step.
var _step := 0.0
var _was_on_floor := false


func _init(player: Player) -> void:
	name = "FeelCamera"
	_player = player
	var eye := player.camera
	cull_mask = eye.cull_mask
	near = eye.near
	far = eye.far
	fov = eye.fov
	environment = eye.environment
	attributes = eye.attributes
	compositor = eye.compositor
	top_level = true
	_cut(player.global_position)


func _ready() -> void:
	global_transform = _player.camera.global_transform
	current = _player.camera.current


# A child's tick comes after its parent's: the player has moved.
func _physics_process(_delta: float) -> void:
	var at := _player.global_position
	var on_floor := _player.movement.on_floor()
	var moved := at - _now
	if moved.length() > JUMP_CUT:
		_cut(at)
	else:
		_before = _now
		_now = at
		if on_floor and _was_on_floor:
			_take_step(moved)
	_was_on_floor = on_floor


## Call once per rendered frame, after the mouse has turned the player.
func follow(delta: float) -> void:
	var eye := _player.camera
	var at := _player.global_position
	if not at.is_equal_approx(_now):
		_cut(at)  # moved between ticks: a respawn
	_step *= exp(-STEP_RATE * delta)
	var body := _before.lerp(_now, Engine.get_physics_interpolation_fraction())
	var turn := eye.global_basis.orthonormalized()
	var seen := body + (eye.global_position - at) + Vector3.UP * _step
	if shake_on:
		moves.tick(delta, _player.movement.slide.active, _wall_side(turn))
	else:
		moves.stop()
	global_transform = Transform3D(turn * Basis(Vector3.BACK, moves.tilt), seen + turn * moves.offset)
	fov = eye.fov


# 1 with a wall on the right, -1 on the left, less when it is ahead or behind, 0 off a wall.
func _wall_side(turn: Basis) -> float:
	var wall := _player.movement.wall
	return clampf(-wall.normal.dot(turn.x) * WALL_SIDE, -1.0, 1.0) if wall.active else 0.0


func _cut(at: Vector3) -> void:
	_before = at
	_now = at
	_step = 0.0


# What the ground's slope doesn't explain is a step: the view starts where it was.
func _take_step(moved: Vector3) -> void:
	var along := Vector2(moved.x, moved.z).length() * STEEPEST
	var rise := moved.y - clampf(moved.y, -along, along)
	if absf(rise) < STEP_FROM:
		return
	_before.y += rise
	_step = clampf(_step - rise, -STEP_MOST, STEP_MOST)
