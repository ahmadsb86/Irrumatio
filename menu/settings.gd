class_name Settings
extends RefCounted

## This player's own settings, kept in user://settings.cfg: mouse sensitivity,
## fullscreen, the camera's shake (FeelCamera.shake_on) and the address last joined. Local only.

const PATH := "user://settings.cfg"
const SECTION := "game"
const MIN_SENSITIVITY := 0.1
const MAX_SENSITIVITY := 3.0

## Times PlayerInput.MOUSE_SENSITIVITY.
static var sensitivity := 1.0
static var fullscreen := false
static var address := ""


static func load_all() -> void:
	var file := ConfigFile.new()
	file.load(PATH)  # a missing file leaves the defaults
	sensitivity = clampf(file.get_value(SECTION, "sensitivity", 1.0) as float, MIN_SENSITIVITY, MAX_SENSITIVITY)
	fullscreen = file.get_value(SECTION, "fullscreen", OS.has_feature("template")) as bool
	FeelCamera.shake_on = file.get_value(SECTION, "shake", true) as bool
	address = file.get_value(SECTION, "address", "") as String


static func save() -> void:
	var file := ConfigFile.new()
	file.set_value(SECTION, "sensitivity", sensitivity)
	file.set_value(SECTION, "fullscreen", fullscreen)
	file.set_value(SECTION, "shake", FeelCamera.shake_on)
	file.set_value(SECTION, "address", address)
	file.save(PATH)


static func apply_window(window: Window) -> void:
	window.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED


## What the graphics card can carry, see Graphics. A level once lowered stays for this launch.
static func apply_graphics(window: Window) -> void:
	if not GameSession.launched:
		Graphics.level = Graphics.level_for(RenderingServer.get_video_adapter_type())
	Graphics.apply(window)


static func toggle_fullscreen(window: Window) -> void:
	fullscreen = not fullscreen
	apply_window(window)
	save()


## The camera reads it every frame, so it works at once.
static func toggle_shake() -> void:
	FeelCamera.shake_on = not FeelCamera.shake_on
	save()
