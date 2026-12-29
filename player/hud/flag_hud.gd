class_name FlagHud
extends Control

## Where both flags are, as two small glass chips either side of the score
## (MatchHud): your team's on the left (mint), the other team's on the right (red). Shape
## tells the state, no words:
##   HOME     the flag standing on its base, a quiet chip;
##   CARRIED  a figure in the carrier's team colour holding it, the chip outlined in that colour;
##   DROPPED  the flag outlined and tipped over on the ground, amber chip.
## While you carry a flag yourself the sides of the screen glow mint, brighter for a
## moment as you take it. A capture lights them once in mint (your team's) or red, over the
## black respawn wipe too. Owning peer only; it only shows what it is told and never sends RPCs.

enum State { HOME, CARRIED, DROPPED }

## The chips' middle line is the score panel's.
const CENTRE_Y := 32.0
const CHIP := Vector2(46, 46)
## From the screen's centre to a chip's near edge: just past the score panel,
## with room for two three-digit scores.
const FROM_CENTRE := 68.0
const GLYPH_SIZE := 36.0
const TIP_ANGLE := deg_to_rad(52.0)
const POP_TIME := 0.3
const POP_SCALE := 0.35
## How fast the carry glow comes and goes (per second, exponential): there in 0.08 s, gone in 0.25 s.
const CARRY_IN_RATE := 30.0
const CARRY_OUT_RATE := 14.0
const GLOW_WIDTH := 90.0
const GLOW_ALPHA := 0.3
## Taking the flag adds this much for a moment.
const TAKE_ALPHA := 0.3
const TAKE_TIME := 0.5
const CAPTURE_WIDTH := 150.0
const CAPTURE_ALPHA := 0.55
const CAPTURE_IN_TIME := 0.06
const CAPTURE_OUT_TIME := 0.7
const POLE_COLOR := HudStyle.TEXT

var _states: Array[State] = [State.HOME, State.HOME]
var _pops: Array[float] = [0.0, 0.0]
var _carrying := false
## 0..1, how far the glow is in.
var _carry := 0.0
## Seconds since you took the flag, and since a team captured one.
var _take_age := INF
var _capture_age := INF
var _capture_color := HudStyle.ACCENT


func _init() -> void:
	name = "FlagHud"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)
	resized.connect(queue_redraw)


func _ready() -> void:
	material = HudStyle.glass_material()


## Call whenever a flag changes, or every frame. States are State values;
## `carrying` is whether you hold the other team's flag yourself.
func update(own_state: int, enemy_state: int, carrying: bool = false) -> void:
	var fresh: Array[int] = [own_state, enemy_state]
	for i in 2:
		if fresh[i] != _states[i]:
			_states[i] = fresh[i] as State
			_pops[i] = 1.0
			queue_redraw()
	if carrying and not _carrying:
		_take_age = 0.0
	_carrying = carrying


## A team just scored: `mine` when it is yours. The flags' states can't tell it, a returned flag goes HOME too.
func on_capture(mine: bool) -> void:
	_capture_age = 0.0
	_capture_color = HudStyle.ACCENT if mine else HudStyle.DANGER


func _process(delta: float) -> void:
	var before := _carry
	var rate := CARRY_IN_RATE if _carrying else CARRY_OUT_RATE
	_carry = FeelEase.approach(_carry, 1.0 if _carrying else 0.0, rate, delta)
	# Asked before they age, so the frame that ends a glow still clears it.
	var busy := _carry != before or _take_age < TAKE_TIME or _capture_age < CAPTURE_IN_TIME + CAPTURE_OUT_TIME
	_take_age += delta
	_capture_age += delta
	for i in 2:
		busy = busy or _pops[i] > 0.0
		_pops[i] = maxf(_pops[i] - delta / POP_TIME, 0.0)
	if busy:
		queue_redraw()


func _draw() -> void:
	var centre := size.x * 0.5
	var out := FROM_CENTRE + CHIP.x * 0.5
	_draw_chip(0, Vector2(centre - out, CENTRE_Y), HudStyle.ACCENT, HudStyle.DANGER)
	_draw_chip(1, Vector2(centre + out, CENTRE_Y), HudStyle.DANGER, HudStyle.ACCENT)
	if _carry > 0.0:
		_draw_glow(GLOW_WIDTH, Color(HudStyle.ACCENT, carry_alpha()))
	if capture_alpha() > 0.0:
		_draw_glow(CAPTURE_WIDTH, Color(_capture_color, capture_alpha()))


# `flag` is the colour of the team it belongs to, `taker` the one that carries it off.
func _draw_chip(index: int, centre: Vector2, flag: Color, taker: Color) -> void:
	var state := _states[index]
	var pop := 1.0 - FeelEase.out_cubic(1.0 - _pops[index])
	var grow := 1.0 + POP_SCALE * pop
	var border := HudStyle.PANEL_BORDER
	if state == State.CARRIED:
		border = taker
	elif state == State.DROPPED:
		border = Color(HudStyle.WARN, 0.8)
	border = border.lerp(Color.WHITE, pop)
	var box := Rect2(centre - CHIP * grow * 0.5, CHIP * grow)
	var style := HudStyle.panel_box(border)
	if state == State.CARRIED:
		style.set_border_width_all(2)
	style.draw(get_canvas_item(), box)
	var glyph := GLYPH_SIZE * grow
	match state:
		State.HOME:
			_draw_flag(centre + Vector2(-0.03, -0.02) * glyph, glyph, flag)
			_draw_ground(centre, glyph, 0.2, Color(HudStyle.TEXT, 0.9))
		State.CARRIED:
			_draw_figure(centre + Vector2(-0.2, 0.0) * glyph, glyph, taker)
			_draw_flag(centre + Vector2(0.24, -0.06) * glyph, glyph * 0.86, flag)
		State.DROPPED:
			_draw_flag(centre + Vector2(-0.07, 0.04) * glyph, glyph, flag, TIP_ANGLE, false)
			_draw_ground(centre, glyph, 0.42, HudStyle.WARN)


## Opacity of the carry glow at the screen's edge, with the flare of taking the flag.
func carry_alpha() -> float:
	return _carry * (GLOW_ALPHA + TAKE_ALPHA * FeelEase.fall(_take_age / TAKE_TIME))


## Opacity of the capture glow at the screen's edge.
func capture_alpha() -> float:
	if _capture_age < CAPTURE_IN_TIME:
		return CAPTURE_ALPHA * FeelEase.out_cubic(_capture_age / CAPTURE_IN_TIME)
	return CAPTURE_ALPHA * FeelEase.fall((_capture_age - CAPTURE_IN_TIME) / CAPTURE_OUT_TIME)


func _draw_glow(width: float, color: Color) -> void:
	_draw_side_glow(0.0, width, color)
	_draw_side_glow(size.x, size.x - width, color)


func _draw_side_glow(edge: float, inner: float, color: Color) -> void:
	var clear := Color(color, 0.0)
	draw_polygon(
		PackedVector2Array([Vector2(edge, 0), Vector2(inner, 0), Vector2(inner, size.y), Vector2(edge, size.y)]),
		PackedColorArray([color, clear, clear, color])
	)


# FlagModel's flat flag, `glyph` pixels across; tipped clockwise about its middle by `angle`.
func _draw_flag(centre: Vector2, glyph: float, color: Color, angle: float = 0.0, filled: bool = true) -> void:
	var place := Transform2D(angle, Vector2(glyph, glyph), 0.0, centre)
	var cloth := PackedVector2Array()
	for point in FlagModel.GLYPH_CLOTH:
		cloth.append(place * Vector2(point.x, -point.y))
	if filled:
		draw_colored_polygon(cloth, color)
	cloth.append(cloth[0])
	draw_polyline(cloth, color, 1.0 if filled else 2.0, true)
	var top := place * Vector2(FlagModel.GLYPH_POLE_TOP.x, -FlagModel.GLYPH_POLE_TOP.y)
	var foot := place * Vector2(FlagModel.GLYPH_POLE_FOOT.x, -FlagModel.GLYPH_POLE_FOOT.y)
	draw_line(top, foot, POLE_COLOR, maxf(glyph * 0.06, 2.0), true)


# What the flag stands or lies on; `reach` is half its width as a share of the glyph.
func _draw_ground(centre: Vector2, glyph: float, reach: float, color: Color) -> void:
	var y := centre.y + 0.42 * glyph
	var middle := centre.x - (0.27 * glyph if reach < 0.3 else 0.0)
	draw_line(Vector2(middle - reach * glyph, y), Vector2(middle + reach * glyph, y), color, 2.0)


# Head and shoulders.
func _draw_figure(centre: Vector2, glyph: float, color: Color) -> void:
	draw_circle(centre + Vector2(0.0, -0.14) * glyph, 0.13 * glyph, color, true, -1.0, true)
	var body := PackedVector2Array()
	var hip := centre + Vector2(0.0, 0.4) * glyph
	for i in 13:
		var angle := PI + PI * i / 12.0
		body.append(hip + Vector2(cos(angle) * 0.22, sin(angle) * 0.36) * glyph)
	draw_colored_polygon(body, color)
