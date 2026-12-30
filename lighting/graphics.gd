class_name Graphics
extends RefCounted

## How much of the lighting this PC can pay for. The level comes from the graphics
## card, and GraphicsGuard lowers it when the card turns out to be too slow. What is
## on at full strength is written in Main.tscn, models/golden_hour.tres and
## project.godot; this only takes things away. Every peer for itself, no RPCs.

## FAST is only for who asks for it (Settings.fast_graphics): as many frames as can be, on any
## card. The others are what a card starts with.
enum Level { FAST, LOW, MEDIUM, HIGH }

const SUN_GROUP := &"sun"
## How wide the sun is, in degrees: shadows are sharp where they start and soft far away.
const SUN_SIZE := 0.6
## The 3D picture is drawn this much smaller on a weak chip, then sharpened up again.
const LOW_SCALE := 0.77

## The hand's share of light from all round: golden_hour.tres's own, with the sky's part
## mixed in as one colour.
const HAND_AMBIENT := Color(0.805, 0.69, 0.845)

static var level := Level.HIGH
## The one Main.tscn uses. Not a constant, because the script changes it.
static var environment: Environment = preload("res://models/golden_hour.tres")
static var _hand_environment: Environment


## The level a graphics card starts with.
static func level_for(adapter: RenderingDevice.DeviceType) -> Level:
	return Level.HIGH if adapter == RenderingDevice.DEVICE_TYPE_DISCRETE_GPU else Level.LOW


## The same light and colours for the camera that draws the first-person hand, without
## what costs a whole second screen: the shade in corners and the bloom are far too big
## for the hand to show, and the world's picture already has them.
static func hand_environment() -> Environment:
	if _hand_environment == null:
		_hand_environment = environment.duplicate() as Environment
		_hand_environment.ssao_enabled = false
		_hand_environment.glow_enabled = false
		# No sky either. The hand's camera sees other lights than the world's, and when two
		# cameras with a sky do, the engine works out the sky's light again every frame.
		_hand_environment.background_mode = Environment.BG_CLEAR_COLOR
		_hand_environment.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
		_hand_environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		_hand_environment.ambient_light_color = HAND_AMBIENT
	return _hand_environment


## Sets everything for `level`. `playing` leaves out the smoothing of the edges, since
## changing that makes the engine prepare every material again, in the middle of a fight.
static func apply(window: Window, playing: bool = false) -> void:
	var high := level == Level.HIGH
	var low := level == Level.LOW
	var fast := level == Level.FAST
	if not playing:
		window.msaa_3d = Viewport.MSAA_4X if high else Viewport.MSAA_2X
	window.screen_space_aa = Viewport.SCREEN_SPACE_AA_SMAA if high else Viewport.SCREEN_SPACE_AA_DISABLED
	window.scaling_3d_mode = Viewport.SCALING_3D_MODE_FSR if low else Viewport.SCALING_3D_MODE_BILINEAR
	window.scaling_3d_scale = LOW_SCALE if low else 1.0
	environment.ssao_enabled = high
	environment.glow_enabled = level >= Level.MEDIUM
	FastLook.apply(fast)
	# More samples than this can't be told apart in a picture, not even with the sun's width.
	var soft := RenderingServer.SHADOW_QUALITY_SOFT_VERY_LOW if fast else RenderingServer.SHADOW_QUALITY_SOFT_LOW
	RenderingServer.directional_soft_shadow_filter_set_quality(soft)
	for node: Node in window.get_tree().get_nodes_in_group(SUN_GROUP):
		var sun := node as DirectionalLight3D
		sun.light_angular_distance = SUN_SIZE if high else 0.0
		sun.directional_shadow_blend_splits = not fast
		sun.directional_shadow_mode = (
			DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if fast else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS
		)
