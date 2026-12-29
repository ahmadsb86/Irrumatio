class_name KnockbackVignette
extends TextureRect

## Subtle red vignette round the screen edges while the player is flying from
## a knockback (PlayerMovement.knocked_back): purple when the hit was heavy,
## blue for an impulse grenade's push (PlayerHud picks the colour).
## It replaces the speed FOV kick, which is held still during a knockback.
## Owning peer only.

## The gradient is white; `modulate` gives it its colour.
const LIGHT_COLOR := Color(0.85, 0.0, 0.0)
const HEAVY_COLOR := Color(0.5, 0.1, 0.95)
const IMPULSE_COLOR := Color(0.15, 0.55, 1.0)
## Strongest edge opacity, at the screen corners.
const MAX_ALPHA := 0.45
## Share of the centre-to-corner distance that stays fully clear.
const CLEAR_SHARE := 0.55
## How fast it comes and goes (per second, exponential): there in 0.07 s, gone in 0.4 s.
const FADE_IN_RATE := 35.0
const FADE_OUT_RATE := 10.0
const TEXTURE_SIZE := 256


func _init() -> void:
	name = "KnockbackVignette"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, CLEAR_SHARE, 1.0])
	gradient.colors = PackedColorArray(
		[Color(Color.WHITE, 0.0), Color(Color.WHITE, 0.0), Color(Color.WHITE, MAX_ALPHA)]
	)
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5 + sqrt(0.5), 0.5)  # radius reaches the corners
	tex.width = TEXTURE_SIZE
	tex.height = TEXTURE_SIZE
	texture = tex
	modulate = Color(LIGHT_COLOR, 0.0)
	visible = false


## Call once per rendered frame: fades in while knocked back, out after, in
## `color` (one of the *_COLOR constants, for what pushed the player last). The
## colour stays as it was while it fades out.
func update(delta: float, knocked_back: bool, color: Color) -> void:
	var target := 1.0 if knocked_back else 0.0
	var rate := FADE_IN_RATE if knocked_back else FADE_OUT_RATE
	var alpha := FeelEase.approach(modulate.a, target, rate, delta)
	modulate = Color(color if knocked_back else modulate, alpha)
	visible = alpha > 0.0
