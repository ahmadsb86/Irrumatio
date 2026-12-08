class_name AiActions
extends RefCounted

## Turns AiBrain's outputs into the same controls a person uses: movement keys,
## jump, swing, throw, item keys and the floor / ramp buttons, sent as input
## events so they take the normal input path (PlayerInput, PlayerMovement).
## Looking is set on the player and camera directly, the way PlayerInput's
## mouse look does, since a headless game has no captured mouse.
## Runs on the AI's own peer only and never sends RPCs.

## Output slots (must match OUTPUTS in training/genome.py).
enum Out { FORWARD, STRAFE, JUMP, TURN, PITCH, ATTACK, THROW, ITEM, FLOOR, RAMP }
const OUTPUT_SIZE := 10
## A movement output past this holds its key.
const MOVE_DEADZONE := 0.33
## A button output past this presses it.
const PRESS_THRESHOLD := 0.5
## Radians the AI can turn in one decision, and its furthest look up / down.
const MAX_TURN := 0.6
const MAX_PITCH := 1.2

## Grid cell of the piece aimed at by the last bat swing (null if none), so
## AiMatchStats can tell the pieces this AI breaks.
var last_swing_cell: Variant = null
var _player: Player
var _keys_down: Dictionary = {}  # Key -> true while this AI holds it
var _throw_held := false


func _init(player: Player) -> void:
	_player = player


func apply(out: PackedFloat32Array) -> void:
	_hold_axis(out[Out.FORWARD], KEY_W, KEY_S)
	_hold_axis(out[Out.STRAFE], KEY_D, KEY_A)
	if out[Out.JUMP] > PRESS_THRESHOLD:
		Input.action_press("ui_accept")
	else:
		Input.action_release("ui_accept")
	_player.rotate_y(out[Out.TURN] * MAX_TURN)
	_player.camera.rotation.x = out[Out.PITCH] * MAX_PITCH

	var held := _player.held_items
	if out[Out.ITEM] > PRESS_THRESHOLD and held.equipped != HeldItems.BUILD:
		_tap_key(KEY_2)
	elif out[Out.ITEM] < -PRESS_THRESHOLD and held.equipped != HeldItems.BAT:
		_tap_key(KEY_1)

	var throw_now := out[Out.THROW] > PRESS_THRESHOLD
	if throw_now != _throw_held:
		_throw_held = throw_now
		_send_mouse(PlayerInput.THROW_BUTTON, throw_now)

	if out[Out.FLOOR] > PRESS_THRESHOLD:
		_tap_action("floor")
	elif out[Out.RAMP] > PRESS_THRESHOLD:
		_tap_action("ramp")
	elif out[Out.ATTACK] > 0.0:
		if held.equipped == HeldItems.BAT and _player.build_ray.is_colliding():
			last_swing_cell = BuildWorld.piece_cell(_player.build_ray.get_collider())
		_tap_action("attack")  # a swing, or a build with the build tool held


## Lets go of everything (respawn countdown, match end).
func release_all() -> void:
	for key: Key in _keys_down.keys():
		_set_key(key, false)
	Input.action_release("ui_accept")
	if _throw_held:
		_throw_held = false
		_send_mouse(PlayerInput.THROW_BUTTON, false)


func _hold_axis(value: float, positive: Key, negative: Key) -> void:
	_set_key(positive, value > MOVE_DEADZONE)
	_set_key(negative, value < -MOVE_DEADZONE)


func _set_key(key: Key, down: bool) -> void:
	if _keys_down.has(key) == down:
		return
	if down:
		_keys_down[key] = true
	else:
		_keys_down.erase(key)
	var ev := InputEventKey.new()
	ev.keycode = key
	ev.physical_keycode = key
	ev.pressed = down
	Input.parse_input_event(ev)


func _tap_key(key: Key) -> void:
	_set_key(key, true)
	_set_key(key, false)


func _tap_action(action: String) -> void:
	for down: bool in [true, false]:
		var ev := InputEventAction.new()
		ev.action = action
		ev.pressed = down
		Input.parse_input_event(ev)


func _send_mouse(button: MouseButton, down: bool) -> void:
	var ev := InputEventMouseButton.new()
	ev.button_index = button
	ev.pressed = down
	Input.parse_input_event(ev)
