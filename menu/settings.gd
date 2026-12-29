class_name Settings
extends RefCounted

## This player's own settings, kept in user://settings.cfg: mouse sensitivity,
## fullscreen and the address last joined. Local only.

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
	address = file.get_value(SECTION, "address", "") as String


static func save() -> void:
	var file := ConfigFile.new()
	file.set_value(SECTION, "sensitivity", sensitivity)
	file.set_value(SECTION, "fullscreen", fullscreen)
	file.set_value(SECTION, "address", address)
	file.save(PATH)


static func apply_window(window: Window) -> void:
	window.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED


## Smooth edges and soft shadows cost a weak, built-in graphics chip too much at full strength.
static func apply_graphics(window: Window) -> void:
	if RenderingServer.get_video_adapter_type() == RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU:
		window.msaa_3d = Viewport.MSAA_2X
		RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW)


static func toggle_fullscreen(window: Window) -> void:
	fullscreen = not fullscreen
	apply_window(window)
	save()
