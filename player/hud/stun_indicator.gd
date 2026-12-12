class_name StunIndicator
extends Control

## Screen centre while stunned, in place of the crosshair (PlayerHud hides
## it): a ring of short radial ticks, red for a light stun and purple for a
## heavy one. Coloured ticks are the stun still to come and grey ones the
## part already served; they turn grey clockwise from the top as it wears
## off. The ring fades and grows in when the stun starts and fades and
## shrinks out after it ends. Owning peer only; it only reads state and
## never sends RPCs.

const TICK_COUNT := 40
const INNER_RADIUS := 56.0
const OUTER_RADIUS := 66.0
const TICK_WIDTH := 2.0
const SERVED := Color(0.55, 0.56, 0.55, 0.25)
## The coloured ticks' opacity, kept low so the ring doesn't hide the fight.
const LEFT_ALPHA := 0.45
## Seconds to fade in fully, and to fade out after the stun ends.
const FADE_IN_TIME := 0.08
const FADE_OUT_TIME := 0.18
## The ring's size (share of full) when fully faded: it grows in from here
## and shrinks back to it on the way out.
const FADED_SCALE := 0.75

## 0..1 of the stun still to come.
var _left := 0.0
## 0 = hidden, 1 = fully shown.
var _shown := 0.0
var _heavy := false


func _init() -> void:
	name = "StunIndicator"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Call once per frame. True while the ring is on screen at all (so the
## crosshair stays hidden until it has faded).
func update(me: Player, delta: float) -> bool:
	if me.is_stunned():
		_left = clampf(me.stun_left / AttackRules.STUN_TIME, 0.0, 1.0)
		_heavy = me.stun_heavy
		_shown = move_toward(_shown, 1.0, delta / FADE_IN_TIME)
	else:
		_left = 0.0
		_shown = move_toward(_shown, 0.0, delta / FADE_OUT_TIME)
	visible = _shown > 0.0
	if visible:
		queue_redraw()
	return visible


## The colour of the ticks still to come: red for light, purple for heavy.
static func stun_color(heavy: bool) -> Color:
	return HudStyle.HEAVY if heavy else HudStyle.DANGER


func _draw() -> void:
	var centre := size * 0.5
	var eased := 1.0 - pow(1.0 - _shown, 3.0)  # quick at first, settling
	var scale_now := lerpf(FADED_SCALE, 1.0, eased)
	var lit := ceili(_left * TICK_COUNT)
	var left_color := Color(stun_color(_heavy), LEFT_ALPHA * eased)
	var served := Color(SERVED, SERVED.a * eased)
	for i in TICK_COUNT:
		# Tick i sits i steps clockwise from the top; the last `lit` are still coloured.
		var angle := TAU * float(i) / TICK_COUNT - PI * 0.5
		var dir := Vector2(cos(angle), sin(angle))
		var color := left_color if i >= TICK_COUNT - lit else served
		var inner := centre + dir * INNER_RADIUS * scale_now
		var outer := centre + dir * OUTER_RADIUS * scale_now
		draw_line(inner, outer, color, TICK_WIDTH, true)
