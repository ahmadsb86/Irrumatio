class_name DeathWipe
extends Control

## Respawn transition: a black screen slides down from the top, holds while the
## player waits to respawn, then slides away top-first to show the new view.
## Owning peer only; it only reads the local player's state and listens to
## PlayerMovement.respawned. It covers as soon as the respawn countdown starts
## (a death, a point by anyone, or a fall), so after a point every player who
## respawns gets it, not only the scorer. Falls start it as soon as you drop
## below PlayerMovement.RESPAWN_Y, before the server answers. A respawn that
## comes with no countdown runs the wipe over a still of the last frame. With
## instant respawns (PlayerHealth.respawn_delay 0) nothing covers the view first:
## the spawn is there at once, under black that is already sliding away.

const COVER_TIME := 0.12
const HOLD_TIME := 0.08
const REVEAL_TIME := 0.18
## Uncover anyway if the respawn hasn't come this long after a fall wipe.
const RESPAWN_TIMEOUT := PlayerHealth.RESPAWN_DELAY + 3.0

enum State { IDLE, COVERING, COVERED, REVEALING }

var _state := State.IDLE
var _respawned := false
var _covered_for := 0.0
var _still: TextureRect
var _black: ColorRect
var _tween: Tween


func _init() -> void:
	name = "DeathWipe"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_still = TextureRect.new()
	_still.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_still.set_anchors_preset(Control.PRESET_FULL_RECT)
	_still.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_still.stretch_mode = TextureRect.STRETCH_SCALE
	_still.visible = false
	add_child(_still)
	_black = ColorRect.new()
	_black.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_black.color = Color.BLACK
	_black.visible = false
	add_child(_black)


## Call once per frame with the local player's position and whether it is
## waiting out the respawn countdown.
func update(delta: float, player_position: Vector3, waiting: bool) -> void:
	var fell := player_position.y < PlayerMovement.RESPAWN_Y and not _is_instant()
	if _state == State.IDLE and (waiting or fell):
		_cover(false)
	if _state == State.COVERED:
		if not waiting:  # the buying time before a match is longer than any timeout
			_covered_for += delta
		if _respawned or _covered_for > RESPAWN_TIMEOUT:
			_reveal()


## PlayerMovement.respawned: the server has put us back at spawn.
func on_respawned() -> void:
	_respawned = true
	if _state == State.IDLE or _state == State.REVEALING:
		if _is_instant():
			_cut()
		else:
			_cover(true)


func _is_instant() -> bool:
	return PlayerHealth.respawn_delay <= 0.0


# Black at once and straight off again. No still: reading the last frame back stalls the game.
func _cut() -> void:
	if _tween:
		_tween.kill()
	_black.visible = true
	_black.position = Vector2.ZERO
	_black.size = size
	_reveal(0.0)


func _cover(freeze: bool) -> void:
	if _tween:
		_tween.kill()
	_respawned = _respawned and freeze
	_covered_for = 0.0
	_state = State.COVERING
	# The viewport still holds the last frame drawn before the respawn moved the camera.
	if freeze and DisplayServer.get_name() != "headless":  # headless has no frame to read
		_still.texture = ImageTexture.create_from_image(get_viewport().get_texture().get_image())
		_still.visible = true
	_black.visible = true
	_black.position = Vector2.ZERO
	_black.size = Vector2(size.x, 0.0)
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_property(_black, "size:y", size.y, COVER_TIME)
	_tween.tween_callback(_on_covered)


func _on_covered() -> void:
	_still.visible = false
	_still.texture = null
	_state = State.COVERED


func _reveal(hold := HOLD_TIME) -> void:
	_state = State.REVEALING
	_respawned = false
	_tween = create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	_tween.tween_interval(hold)
	# Top edge moves down while the bottom stays put: it shrinks from the top.
	_tween.tween_property(_black, "position:y", size.y, REVEAL_TIME)
	_tween.parallel().tween_property(_black, "size:y", 0.0, REVEAL_TIME)
	_tween.tween_callback(_on_revealed)


func _on_revealed() -> void:
	_black.visible = false
	_state = State.IDLE
