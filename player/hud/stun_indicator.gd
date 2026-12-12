class_name StunIndicator
extends Control

## Screen centre while stunned, in place of the crosshair (PlayerHud hides
## it): the kind of stun ("LIGHT" / "HEAVY") ringed by short radial
## ticks. Red ticks are the stun still to come and grey ones the part already
## served; they turn grey clockwise from the top as it wears off. Owning peer
## only; it only reads state and never sends RPCs.

const TICK_COUNT := 40
const INNER_RADIUS := 56.0
const OUTER_RADIUS := 66.0
const TICK_WIDTH := 2.0
const SERVED := Color(0.55, 0.56, 0.55, 0.4)
## The red ticks' opacity.
const LEFT_ALPHA := 0.7
const TEXT_SIZE := 11
const TEXT_SPACING := 3

## 0..1 of the stun still to come.
var _left := 0.0
var _label: Label


func _init() -> void:
	name = "StunIndicator"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_label = HudStyle.label(TEXT_SIZE, HudStyle.TEXT, HudStyle.SEMIBOLD, TEXT_SPACING)
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.add_theme_color_override("font_shadow_color", Color.TRANSPARENT)  # flat, no drop shadow
	add_child(_label)
	visible = false


## Call once per frame.
func update(me: Player) -> void:
	visible = me.is_stunned()
	if not visible:
		return
	_left = clampf(me.stun_left / AttackRules.STUN_TIME, 0.0, 1.0)
	_label.text = "HEAVY" if me.stun_heavy else "LIGHT"
	_label.size = _label.get_combined_minimum_size()
	_label.position = (size - _label.size) * 0.5
	queue_redraw()


func _draw() -> void:
	var centre := size * 0.5
	var lit := ceili(_left * TICK_COUNT)
	for i in TICK_COUNT:
		# Tick i sits i steps clockwise from the top; the last `lit` are still red.
		var angle := TAU * float(i) / TICK_COUNT - PI * 0.5
		var dir := Vector2(cos(angle), sin(angle))
		var color := Color(HudStyle.DANGER, LEFT_ALPHA) if i >= TICK_COUNT - lit else SERVED
		draw_line(centre + dir * INNER_RADIUS, centre + dir * OUTER_RADIUS, color, TICK_WIDTH, true)
