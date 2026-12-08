class_name KnockbackVignette
extends TextureRect

## Subtle red vignette round the screen edges while the player is flying from
## a knockback (PlayerMovement.knocked_back). It replaces the speed FOV kick,
## which is held still during a knockback. Owning peer only.

const COLOR := Color(0.85, 0.0, 0.0)
## Strongest edge opacity, at the screen corners.
const MAX_ALPHA := 0.45
## Share of the centre-to-corner distance that stays fully clear.
const CLEAR_SHARE := 0.55
const FADE_IN_SPEED := 12.0
const FADE_OUT_SPEED := 4.0
const TEXTURE_SIZE := 256


func _init() -> void:
	name = "KnockbackVignette"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	stretch_mode = TextureRect.STRETCH_SCALE
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, CLEAR_SHARE, 1.0])
	gradient.colors = PackedColorArray([Color(COLOR, 0.0), Color(COLOR, 0.0), Color(COLOR, MAX_ALPHA)])
	var tex := GradientTexture2D.new()
	tex.gradient = gradient
	tex.fill = GradientTexture2D.FILL_RADIAL
	tex.fill_from = Vector2(0.5, 0.5)
	tex.fill_to = Vector2(0.5 + sqrt(0.5), 0.5)  # radius reaches the corners
	tex.width = TEXTURE_SIZE
	tex.height = TEXTURE_SIZE
	texture = tex
	modulate.a = 0.0
	visible = false


## Call once per rendered frame: fades in while knocked back, out after.
func update(delta: float, knocked_back: bool) -> void:
	var target := 1.0 if knocked_back else 0.0
	var speed := FADE_IN_SPEED if knocked_back else FADE_OUT_SPEED
	modulate.a = move_toward(modulate.a, target, speed * delta)
	visible = modulate.a > 0.0
