class_name LightingTests
extends RefCounted

## The lighting: what each graphics level turns on, when the picture gets simpler on a
## slow PC, and that the clouds leave the sun and the arena free. Run by
## tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_graphics_level_for_card",
	"test_graphics_levels_take_effects_away",
	"test_fast_graphics_can_be_undone",
	"test_fast_graphics_ask_for_their_renderer",
	"test_old_settings_still_mean_fast",
	"test_graphics_guard_needs_most_frames_slow",
	"test_the_hand_pays_for_no_effects",
	"test_clouds_stay_low_and_far",
	"test_land_melts_into_the_same_haze",
]
const LAND_SHADER := "res://scenery/far_clay.gdshader"
const NEAREST_CLOUD := 150.0
## How high the sun's lower edge stands, in degrees.
const SUN_EDGE := 19.7

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_graphics_level_for_card() -> bool:
	t.check_eq(Graphics.level_for(RenderingDevice.DEVICE_TYPE_DISCRETE_GPU), Graphics.Level.HIGH, "a real card")
	t.check_eq(Graphics.level_for(RenderingDevice.DEVICE_TYPE_INTEGRATED_GPU), Graphics.Level.LOW, "a built-in chip")
	return true


func test_graphics_levels_take_effects_away() -> bool:
	var before := Graphics.level
	Graphics.level = Graphics.Level.LOW
	Graphics.apply(t.root)
	t.check(not Graphics.environment.ssao_enabled and not Graphics.environment.glow_enabled, "low has no extras")
	t.check(t.root.scaling_3d_scale < 1.0, "low draws a smaller picture")
	Graphics.level = Graphics.Level.HIGH
	Graphics.apply(t.root)
	t.check(Graphics.environment.ssao_enabled and Graphics.environment.glow_enabled, "high has them all")
	t.check_eq(t.root.scaling_3d_scale, 1.0, "high draws the whole picture")
	Graphics.level = before
	Graphics.apply(t.root)
	return true


func test_fast_graphics_can_be_undone() -> bool:
	var before := Graphics.level
	var clay := load("res://models/clay_tile.tres") as StandardMaterial3D
	var land := load(LAND_SHADER) as Shader
	Graphics.level = Graphics.Level.HIGH
	Graphics.apply(t.root)
	var code := land.code
	var shading := clay.shading_mode
	var prints := clay.normal_enabled
	Graphics.level = Graphics.Level.FAST
	Graphics.apply(t.root)
	var copy := FastLook.copy_of(clay)
	t.check(not Graphics.environment.ssao_enabled and not Graphics.environment.glow_enabled, "fast has no extras")
	t.check_eq(t.root.scaling_3d_scale, 1.0, "fast still draws the whole picture")
	t.check_eq(clay.shading_mode, BaseMaterial3D.SHADING_MODE_PER_VERTEX, "clay is lit at its corners")
	t.check("vertex_lighting, shadows_disabled" in land.code, "and so is the land")
	Graphics.level = Graphics.Level.HIGH
	Graphics.apply(t.root)
	t.check_eq(clay.shading_mode, shading, "the clay is as it was")
	t.check_eq(copy.shading_mode, shading, "a copy made meanwhile too")
	t.check_eq(clay.normal_enabled, prints, "with or without finger prints, as before")
	t.check_eq(copy.normal_enabled, prints, "a copy too")
	t.check_eq(land.code, code, "the land is as it was")
	Graphics.level = before
	Graphics.apply(t.root)
	return true


func test_fast_graphics_ask_for_their_renderer() -> bool:
	const FILE := "user://test_renderer.cfg"
	Settings.save_renderer(true, FILE)
	var file := ConfigFile.new()
	t.check_eq(file.load(FILE), OK, "the engine has a file to read")
	t.check_eq(file.get_value("rendering", "renderer/rendering_method", ""), "mobile", "that names the renderer")
	Settings.save_renderer(false, FILE)
	t.check(not FileAccess.file_exists(FILE), "without fast graphics there is none")
	var wanted: String = ProjectSettings.get_setting("application/config/project_settings_override.template", "")
	t.check_eq(wanted, Settings.RENDERER_PATH, "and the exported game looks for it there")
	return true


func test_old_settings_still_mean_fast() -> bool:
	const FILE := "user://test_settings.cfg"
	var before := Settings.look
	var vsync := Settings.vsync
	var limit := Settings.fps_limit
	var file := ConfigFile.new()
	file.set_value(Settings.SECTION, "fast_graphics", true)
	file.save(FILE)
	Settings.load_all(FILE)
	t.check_eq(Settings.look, Settings.Look.FAST, "saved before there was a middle one")
	Settings.look = Settings.Look.MIDDLE
	Settings.save(FILE)
	Settings.look = Settings.Look.NORMAL
	Settings.load_all(FILE)
	t.check_eq(Settings.look, Settings.Look.MIDDLE, "and the middle one is kept")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	Settings.look = before
	Settings.vsync = vsync
	Settings.fps_limit = limit
	return true


func test_graphics_guard_needs_most_frames_slow() -> bool:
	var slow := GraphicsGuard.MOST_MS + 1.0
	t.check(not GraphicsGuard.too_slow([1.0, 1.0, slow, 1.0, 1.0]), "one long frame is no reason")
	t.check(GraphicsGuard.too_slow([slow, slow, 1.0, slow, slow]), "most frames long is")
	return true


func test_the_hand_pays_for_no_effects() -> bool:
	var hand := Graphics.hand_environment()
	t.check(not hand.ssao_enabled and not hand.glow_enabled, "no second screen of effects")
	t.check(hand.ambient_light_source == Environment.AMBIENT_SOURCE_COLOR, "no second sky")
	t.check_eq(hand.adjustment_saturation, Graphics.environment.adjustment_saturation, "the world's colours")
	t.check(hand != Graphics.environment, "the world's own is left alone")
	return true


func test_clouds_stay_low_and_far() -> bool:
	var places := Clouds.places()
	t.check_eq(places.size(), Clouds.COUNT, "every cloud has a place")
	for i in places.size():
		var at := places[i]
		var away := Vector2(at.origin.x, at.origin.z).length()
		var top := (at * CloudMesh.build(i % CloudMesh.SHAPES.size()).get_aabb()).end.y
		t.check(away > NEAREST_CLOUD, "cloud %d is far from the arena" % i)
		t.check(top / away < tan(deg_to_rad(SUN_EDGE)), "cloud %d stays under the sun" % i)
	return true


# The land mixes its own fog (scenery/far_clay.gdshader), so its numbers must follow the world's.
func test_land_melts_into_the_same_haze() -> bool:
	var code := (load(LAND_SHADER) as Shader).code
	var fog := Graphics.environment
	var glow := fog.fog_light_color
	var wanted: Dictionary[String, String] = {
		"haze : source_color": "vec3(%s, %s, %s)" % [glow.r, glow.g, glow.b].map(_short),
		"haze_strength": _short(fog.fog_light_energy),
		"haze_begin": _short(fog.fog_depth_begin),
		"haze_end": _short(fog.fog_depth_end),
		"haze_curve": _short(fog.fog_depth_curve),
	}
	for title: String in wanted:
		t.check("%s = %s;" % [title, wanted[title]] in code, "%s is the world's, %s" % [title, wanted[title]])
	return true


# As written in a shader: 20.0, 0.617.
static func _short(number: float) -> String:
	return str(snappedf(number, 0.001))
