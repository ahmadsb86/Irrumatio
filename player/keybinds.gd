class_name Keybinds
extends RefCounted

## Which key or mouse button does what for this player, kept in user://keybinds.cfg.
## The game's code only knows the default keys. This stands between it and the real keyboard:
## translate() turns a press into the default key of what it is set to do, and is_down() looks
## at the key set for a default one. Replays, bots and tests hand in default keys themselves,
## so they never pass through here. Local only.
## A code is a Key, or a mouse button as a negative number.

const PATH := "user://keybinds.cfg"
const SECTION := "keys"
const NONE := 0
## Opens the menu that changes the others, so it stays what it is.
const FIXED: Array[int] = [KEY_ESCAPE, KEY_META]
## The default code of everything a player can do, and its name in the menu.
const ACTIONS: Dictionary[int, String] = {
	KEY_W: "Forward",
	KEY_S: "Back",
	KEY_A: "Left",
	KEY_D: "Right",
	KEY_SPACE: "Jump",
	KEY_CTRL: "Slide",
	KEY_ALT: "Teleport",
	-MOUSE_BUTTON_LEFT: "Attack",
	-MOUSE_BUTTON_RIGHT: "Heavy",
	KEY_F: "Throw bat",
	-MOUSE_BUTTON_XBUTTON1: "Floor",
	-MOUSE_BUTTON_MIDDLE: "Ramp",
	KEY_1: "Bat",
	KEY_2: "Build",
	KEY_X: "Cross",
	KEY_V: "Ortho",
	KEY_Z: "Zone",
	KEY_Q: "Impulse",
	KEY_E: "Smoke",
	KEY_R: "Capture",
	-MOUSE_BUTTON_WHEEL_DOWN: "Next item",
	-MOUSE_BUTTON_WHEEL_UP: "Prev item",
	KEY_C: "Shop",
	KEY_F3: "Stats",
}
## The input actions the game asks for, by the default code they stand for.
const INPUT_ACTIONS: Dictionary[StringName, int] = {
	&"attack": -MOUSE_BUTTON_LEFT,
	&"floor": -MOUSE_BUTTON_XBUTTON1,
	&"ramp": -MOUSE_BUTTON_MIDDLE,
	&"ui_accept": KEY_SPACE,
}
const MOUSE_NAMES: Dictionary[int, String] = {
	MOUSE_BUTTON_LEFT: "LMB",
	MOUSE_BUTTON_RIGHT: "RMB",
	MOUSE_BUTTON_MIDDLE: "MMB",
	MOUSE_BUTTON_WHEEL_UP: "Wheel up",
	MOUSE_BUTTON_WHEEL_DOWN: "Wheel down",
	MOUSE_BUTTON_WHEEL_LEFT: "Wheel left",
	MOUSE_BUTTON_WHEEL_RIGHT: "Wheel right",
	MOUSE_BUTTON_XBUTTON1: "Mouse 4",
	MOUSE_BUTTON_XBUTTON2: "Mouse 5",
}
## For the small labels on the HUD.
const SHORT_NAMES: Dictionary[int, String] = {
	-MOUSE_BUTTON_WHEEL_UP: "WHL",
	-MOUSE_BUTTON_WHEEL_DOWN: "WHL",
	-MOUSE_BUTTON_WHEEL_LEFT: "WHL",
	-MOUSE_BUTTON_WHEEL_RIGHT: "WHL",
	-MOUSE_BUTTON_XBUTTON1: "M4",
	-MOUSE_BUTTON_XBUTTON2: "M5",
	KEY_BACKSPACE: "Bksp",
	KEY_CAPSLOCK: "Caps",
	KEY_PAGEUP: "PgUp",
	KEY_PAGEDOWN: "PgDn",
}

## While the menu waits for a key, presses do nothing in the game.
static var capturing := false
## Goes up with every change, for what draws the keys.
static var version := 0
## Default code -> the one set for it, and the other way round. Only what was changed.
static var _set_for: Dictionary[int, int] = {}
static var _does: Dictionary[int, int] = {}
## The physics frame a wheel last turned in: it is never held down.
static var _wheel_turned: Dictionary[int, int] = {}


## The code set for a default one.
static func bound(default_code: int) -> int:
	return _set_for.get(default_code, default_code)


## Whether the key set for a default one is held now.
static func is_down(default_code: int) -> bool:
	var code := bound(default_code)
	if code > NONE:
		return Input.is_key_pressed(code as Key)
	if _is_wheel(code):
		# Long enough for the next physics tick to see it.
		return Engine.get_physics_frames() - int(_wheel_turned.get(code, -2)) <= 1
	return Input.is_mouse_button_pressed(-code as MouseButton)


## A real press or release as the default key of what it does now; null when it does nothing.
static func translate(event: InputEvent) -> InputEvent:
	if capturing:
		return null
	if _set_for.is_empty():
		return event
	var code := code_of(event)
	if code == NONE:
		return event
	if _is_wheel(code) and event.is_pressed():
		_wheel_turned[code] = Engine.get_physics_frames()
	var action: int = _does.get(code, NONE)
	if action == NONE:
		# Its own action went to another key, or it never had one (Escape).
		return null if _set_for.has(code) else event
	if event.is_echo() and action < NONE:
		return null  # a held key repeats, a held button does not
	var out := event_for(action)
	out.set(&"pressed", event.is_pressed())
	if action > NONE:
		out.set(&"echo", event.is_echo())
	return out


static func code_of(event: InputEvent) -> int:
	var key := event as InputEventKey
	if key:
		return key.keycode
	var mouse := event as InputEventMouseButton
	return -mouse.button_index if mouse else NONE


static func event_for(code: int) -> InputEvent:
	if code < NONE:
		var mouse := InputEventMouseButton.new()
		mouse.button_index = -code as MouseButton
		return mouse
	var key := InputEventKey.new()
	key.keycode = code as Key
	return key


## Sets the key for a default one. What had that key gets this one's old key, so nothing is
## ever left without. False when the key can't be used.
static func rebind(default_code: int, code: int) -> bool:
	if code == NONE or code in FIXED:
		return false
	var other: int = _does.get(code, code if ACTIONS.has(code) and not _set_for.has(code) else NONE)
	var old := bound(default_code)
	if other != NONE:
		_put(other, old)
	_put(default_code, code)
	_refresh()
	return true


static func reset() -> void:
	_set_for.clear()
	_refresh()


static func is_default() -> bool:
	return _set_for.is_empty()


## In words, for the menu.
static func name_of(code: int) -> String:
	if code < NONE:
		return MOUSE_NAMES.get(-code, "Mouse %d" % -code)
	# The engine spells signs out ("BracketLeft"); their codes are the signs themselves.
	return String.chr(code) if code > KEY_SPACE and code < KEY_ESCAPE else OS.get_keycode_string(code as Key)


## As short as it can be, for the HUD.
static func short_name(code: int) -> String:
	return SHORT_NAMES.get(code, name_of(code))


static func load_all(path := PATH) -> void:
	_set_for.clear()
	var file := ConfigFile.new()
	file.load(path)  # a missing file leaves the defaults
	var used: Dictionary[int, int] = {}  # code -> the action on it
	for action in ACTIONS:
		var value: Variant = file.get_value(SECTION, _saved_name(action), NONE)
		if not value is int or value == NONE:
			continue
		var code := value as int
		if code in FIXED or used.has(code):
			_set_for.clear()  # a damaged file: two things on one key
			_refresh()
			return
		used[code] = action
		_put(action, code)
	for action in ACTIONS:
		if file.has_section_key(SECTION, _saved_name(action)):
			continue
		# An action newer than the file, whose key the player gave to something else: it gets
		# the key that was freed, as if they had been swapped.
		var code := action
		while used.has(code):
			code = used[code]
		used[code] = action
		_put(action, code)
	_refresh()


static func save(path := PATH) -> void:
	var file := ConfigFile.new()
	for action in _set_for:
		file.set_value(SECTION, _saved_name(action), _set_for[action])
	file.save(path)


static func _put(action: int, code: int) -> void:
	if action == code:
		_set_for.erase(action)
	else:
		_set_for[action] = code


static func _refresh() -> void:
	_does.clear()
	for action in _set_for:
		_does[_set_for[action]] = action
	version += 1


static func _saved_name(action: int) -> String:
	return ACTIONS[action].to_snake_case()


static func _is_wheel(code: int) -> bool:
	return code <= -MOUSE_BUTTON_WHEEL_UP and code >= -MOUSE_BUTTON_WHEEL_RIGHT
