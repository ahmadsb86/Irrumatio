class_name KoBanner
extends Control

## Shown when you knock someone out: "KO" in a diamond near the top of the
## screen (clear of the crosshair) with the knocked-out player's name under
## it, on frosted glass. It snaps in, then fades.
## Owning peer only; CombatFeed calls show_ko().

## Diamond centre, as a share of the screen height.
const CENTRE_Y := 0.19
## Half the diamond's diagonal, in pixels.
const RADIUS := 38.0
const BORDER_WIDTH := 1.5
const KO_SIZE := 26
const NAME_SIZE := 14
const NAME_GAP := 22.0
const POP_TIME := 0.15
const HOLD_TIME := 1.8
const FADE_TIME := 0.4

var _scale := 1.0
var _alpha := 0.0
var _target_name := ""
var _tween: Tween
## The diamond's glass fill: its own item, so the glass shader never touches the text.
var _glass: Polygon2D


func _init() -> void:
	name = "KoBanner"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	_glass = Polygon2D.new()
	_glass.material = HudStyle.glass_material()
	_glass.color = HudStyle.PANEL_BG
	_glass.show_behind_parent = true
	_glass.visible = false
	add_child(_glass)


func show_ko(target_name: String) -> void:
	_target_name = target_name
	if _tween:
		_tween.kill()
	_scale = 1.25
	_alpha = 0.0
	_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_tween.tween_method(_set_scale, 1.25, 1.0, POP_TIME)
	_tween.tween_method(_set_alpha, 0.0, 1.0, POP_TIME * 0.6)
	_tween.chain().tween_interval(HOLD_TIME)
	_tween.chain().tween_method(_set_alpha, 1.0, 0.0, FADE_TIME).set_trans(Tween.TRANS_QUAD)
	_tween.tween_method(_set_scale, 1.0, 0.9, FADE_TIME).set_trans(Tween.TRANS_QUAD)


func _set_scale(value: float) -> void:
	_scale = value
	queue_redraw()


func _set_alpha(value: float) -> void:
	_alpha = value
	queue_redraw()


func _draw() -> void:
	_glass.visible = _alpha > 0.0
	if _alpha <= 0.0:
		return
	var centre := Vector2(size.x * 0.5, size.y * CENTRE_Y)
	var radius := RADIUS * _scale
	_glass.polygon = _diamond(centre, radius)
	_glass.color.a = _alpha
	_outline(centre, radius, Color(HudStyle.ACCENT, _alpha), BORDER_WIDTH)
	var ko_font := HudStyle.font(HudStyle.SEMIBOLD)
	var ko_baseline := ko_font.get_ascent(KO_SIZE) * 0.5 - ko_font.get_descent(KO_SIZE) * 0.25
	# Scaled as a whole: whole font sizes would make the letters jump from step to step.
	draw_set_transform(centre, 0.0, Vector2.ONE * _scale)
	HudStyle.draw_text(self, "KO", 0.0, ko_baseline, KO_SIZE, Color(HudStyle.TEXT, _alpha), HudStyle.SEMIBOLD)
	draw_set_transform(Vector2.ZERO)
	var name_baseline := centre.y + RADIUS + NAME_GAP
	HudStyle.draw_text(
		self, _target_name, centre.x, name_baseline, NAME_SIZE, Color(HudStyle.TEXT, _alpha * 0.85), HudStyle.SEMIBOLD
	)


func _diamond(centre: Vector2, radius: float) -> PackedVector2Array:
	return PackedVector2Array(
		[
			centre + Vector2(0, -radius),
			centre + Vector2(radius, 0),
			centre + Vector2(0, radius),
			centre + Vector2(-radius, 0),
		]
	)


func _outline(centre: Vector2, radius: float, color: Color, width: float) -> void:
	var points := _diamond(centre, radius)
	points.append(points[0])
	draw_polyline(points, color, width, true)
