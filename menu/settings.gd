class_name Settings
extends RefCounted

## This player's own settings, kept in user://settings.cfg: mouse sensitivity,
## fullscreen, vsync, the frame rate limit, the camera's shake (FeelCamera.shake_on), the weapon's
## bob (HandSway.bob), the minimap's size and zoom, and the address last joined. Local only.
## Middle and fast graphics need another renderer, which the engine can only choose at launch: it
## reads RENDERER_PATH then (project.godot's project_settings_override, exported games only).

## NORMAL is what the card can carry. MIDDLE is the same picture from the engine's lighter
## renderer, which has no soft shade in corners and harder shadows. FAST is Graphics.Level.FAST on that
## renderer: a plainer picture for as many frames as can be.
enum Look { NORMAL, MIDDLE, FAST }

const PATH := "user://settings.cfg"
const SECTION := "game"
const RENDERER_PATH := "user://renderer.cfg"
## The engine's lighter renderer, over DirectX 12, which shows a frame quicker than Vulkan.
const LIGHT_RENDERER: Dictionary[String, String] = {
	"renderer/rendering_method": "mobile",
	"rendering_device/driver.windows": "d3d12",
}
const MIN_SENSITIVITY := 0.1
const MAX_SENSITIVITY := 3.0
## Twice the bob the hand was made with; 0 keeps it still.
const MAX_BOB := 2.0
const DEFAULT_BOB := 0.0
## The default once, which every save wrote down under "weapon_bob", chosen or not.
const OLD_BOB := 1.0
const MIN_FPS := 30
const FPS_STEP := 10
## The slider's far end: as many frames as the PC can draw.
const NO_FPS_LIMIT := 500
const DEFAULT_MAP_SIZE := 0.8
## The default once, which every save wrote down under "map_size", chosen or not.
const OLD_MAP_SIZE := 1.0
const MIN_MAP_SIZE := 0.6
## Beside the pause menu, which shows the minimap too, there is no room for more.
const MAX_MAP_SIZE := 1.2
const MAX_MAP_ZOOM := 4.0

## Times PlayerInput.MOUSE_SENSITIVITY.
static var sensitivity := 1.0
static var fullscreen := false
## Waits for the screen, so the frame rate stops at its refresh rate.
static var vsync := true
static var fps_limit := NO_FPS_LIMIT
## Works from the next launch.
static var look := Look.NORMAL
## The one this launch began with.
static var look_now := Look.NORMAL
## Times Minimap.PANEL_SIZE.
static var map_size := DEFAULT_MAP_SIZE
## 1 shows the whole arena; above that, a part of it around the player.
static var map_zoom := 1.0
static var address := ""


static func load_all(path := PATH) -> void:
	var file := ConfigFile.new()
	file.load(path)  # a missing file leaves the defaults
	sensitivity = clampf(file.get_value(SECTION, "sensitivity", 1.0) as float, MIN_SENSITIVITY, MAX_SENSITIVITY)
	fullscreen = file.get_value(SECTION, "fullscreen", OS.has_feature("template")) as bool
	vsync = file.get_value(SECTION, "vsync", true) as bool
	fps_limit = clampi(file.get_value(SECTION, "fps_limit", NO_FPS_LIMIT) as int, MIN_FPS, NO_FPS_LIMIT)
	# Before there was a middle one, a file only said whether they were fast.
	var before := Look.FAST if file.get_value(SECTION, "fast_graphics", false) else Look.NORMAL
	look = clampi(file.get_value(SECTION, "look", before) as int, Look.NORMAL, Look.FAST) as Look
	FeelCamera.shake_on = file.get_value(SECTION, "shake", true) as bool
	var old_bob := file.get_value(SECTION, "weapon_bob", OLD_BOB) as float
	if is_equal_approx(old_bob, OLD_BOB):
		old_bob = DEFAULT_BOB
	HandSway.bob = clampf(file.get_value(SECTION, "bob", old_bob) as float, 0.0, MAX_BOB)
	var old_size := file.get_value(SECTION, "map_size", OLD_MAP_SIZE) as float
	if is_equal_approx(old_size, OLD_MAP_SIZE):
		old_size = DEFAULT_MAP_SIZE
	map_size = clampf(file.get_value(SECTION, "map_scale", old_size) as float, MIN_MAP_SIZE, MAX_MAP_SIZE)
	map_zoom = clampf(file.get_value(SECTION, "map_zoom", 1.0) as float, 1.0, MAX_MAP_ZOOM)
	address = file.get_value(SECTION, "address", "") as String


static func save(path := PATH) -> void:
	var file := ConfigFile.new()
	file.set_value(SECTION, "sensitivity", sensitivity)
	file.set_value(SECTION, "fullscreen", fullscreen)
	file.set_value(SECTION, "vsync", vsync)
	file.set_value(SECTION, "fps_limit", fps_limit)
	file.set_value(SECTION, "look", look)
	file.set_value(SECTION, "shake", FeelCamera.shake_on)
	file.set_value(SECTION, "bob", HandSway.bob)
	file.set_value(SECTION, "map_scale", map_size)
	file.set_value(SECTION, "map_zoom", map_zoom)
	file.set_value(SECTION, "address", address)
	file.save(path)


static func apply_window(window: Window) -> void:
	window.mode = Window.MODE_FULLSCREEN if fullscreen else Window.MODE_WINDOWED


## What the graphics card can carry, see Graphics. A level once lowered stays for this launch.
static func apply_graphics(window: Window) -> void:
	if not GameSession.launched:
		look_now = look
		var fitting := Graphics.level_for(RenderingServer.get_video_adapter_type())
		Graphics.level = Graphics.Level.FAST if look == Look.FAST else fitting
		if MatchBench.asked_level() >= 0:
			Graphics.level = MatchBench.asked_level() as Graphics.Level
	Graphics.apply(window)
	apply_frame_rate()


static func apply_frame_rate() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED if vsync else DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0 if fps_limit >= NO_FPS_LIMIT else fps_limit


## Normal, middle, fast and round again. The lighter ones turn vsync off too, which would
## hold the frames back to the screen's rate.
static func next_look() -> void:
	look = ((look + 1) % Look.size()) as Look
	if look != Look.NORMAL:
		vsync = false
		apply_frame_rate()
	save_renderer(look != Look.NORMAL)
	save()


static func save_renderer(light: bool, path := RENDERER_PATH) -> void:
	if not light:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
		return
	var file := ConfigFile.new()
	for key in LIGHT_RENDERER:
		file.set_value("rendering", key, LIGHT_RENDERER[key])
	file.save(path)


static func toggle_vsync() -> void:
	vsync = not vsync
	apply_frame_rate()
	save()


## Works at once; the pause menu saves it when it closes, like the sensitivity.
static func set_fps_limit(value: int) -> void:
	fps_limit = value
	apply_frame_rate()


static func toggle_fullscreen(window: Window) -> void:
	fullscreen = not fullscreen
	apply_window(window)
	save()


## The camera reads it every frame, so it works at once.
static func toggle_shake() -> void:
	FeelCamera.shake_on = not FeelCamera.shake_on
	save()
