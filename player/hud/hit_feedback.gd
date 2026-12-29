class_name HitFeedback
extends Control

## Combat feedback round the crosshair: a hit marker when your hit lands (heavier
## for a heavy hit, red and heaviest for a knockout), damage numbers that float up from the player
## you hit, and an arc pointing where a hit on you came from (red, purple
## for a heavy hit, blue for an impulse grenade's push). Owning peer only; fed by CombatWatcher's signals.

## An impulse grenade that went off at `from` pushed this player.
signal pushed(from: Vector3)

enum Marker { LIGHT, HEAVY, KO }

## Age of something not drawn yet: its first frame always shows its very start,
## however long that frame took.
const UNSEEN := -1.0

const MARKER_GAP := 6.0
const MARKER_LENGTH := 7.0
## By Marker: size, line width, how much wider it starts, and the seconds it
## holds and then fades.
const MARKER_SCALE: Array[float] = [1.0, 1.2, 1.4]
const MARKER_WIDTH: Array[float] = [1.5, 2.25, 2.75]
const MARKER_WIDER: Array[float] = [0.35, 0.5, 0.6]
const MARKER_HOLD: Array[float] = [0.12, 0.17, 0.3]
const MARKER_FADE: Array[float] = [0.2, 0.25, 0.4]
## Seconds from its wide start to its own size.
const MARKER_SNAP_TIME := 0.06

const NUMBER_TIME := 0.9
## Of which it can be read at full strength.
const NUMBER_HOLD := 0.5
const NUMBER_RISE := 46.0
const NUMBER_SIZE := 18
## Same spaced-out HUD lettering as the panel labels.
const NUMBER_SPACING := 1
## Metres above the hit player's feet (just over the Dummy's head).
const NUMBER_HEAD_HEIGHT := 1.1
## Up close the head is off screen, so numbers stay this far inside the edges.
const NUMBER_EDGE := 70.0
## ...and below this share of the screen height, so a rising number stays clear of the KO name (KoBanner).
const NUMBER_TOP := 0.4
## Random sideways spread (pixels) so quick hits don't stack.
const NUMBER_SPREAD := 24.0
## Damage at or above this counts as a big hit (bigger, brighter number).
const BIG_HIT := PlayerHealth.HIT_DAMAGE

const ARC_RADIUS := 110.0
const ARC_HALF_ANGLE := deg_to_rad(22.0)
const ARC_WIDTH := 3.0
const ARC_ALPHA := 0.85
const ARC_TIME := 1.2
const ARC_HOLD := 0.35
## It starts this much further out and settles in.
const ARC_SETTLE := 12.0
const ARC_SETTLE_TIME := 0.09

var camera: Camera3D
## The local player: its stun_heavy (set with the hit, before the health
## drop arrives) tells whether a hit on it was heavy.
var me: Player
## Time.get_ticks_msec() of the last impulse push on this player; -1 before any.
var last_impulse_ms := -1
var _marker_age := INF
var _marker_kind := Marker.LIGHT
## Each: {pos: Vector3, text: String, color: Color, big: bool, age: float}
var _numbers: Array[Dictionary] = []
## Each: {from: Vector3, age: float, color: Color}
var _arcs: Array[Dictionary] = []
## Something was on screen last frame, so an empty frame must clear it.
var _drawn := false


func _init(p_me: Player) -> void:
	me = p_me
	camera = p_me.camera
	name = "HitFeedback"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func on_opponent_hurt(target: Player, amount: float, mine: bool) -> void:
	if not mine:
		return
	_marker(Marker.HEAVY if target.stun_heavy else Marker.LIGHT)  # set with the hit, before the health
	_number(target.global_position, "-%d" % roundi(amount), amount >= BIG_HIT)


func on_opponent_down(_target: Player, _fell: bool, mine: bool) -> void:
	if not mine:
		return
	_marker(Marker.KO)  # the KO diamond names them


func on_self_hurt(_amount: float, from: Vector3) -> void:
	_arcs.append({"from": from, "age": UNSEEN, "color": StunIndicator.stun_color(me.stun_heavy)})


## An impulse grenade that went off at `from` pushed this player (no damage).
func on_impulse(from: Vector3) -> void:
	last_impulse_ms = Time.get_ticks_msec()
	_arcs.append({"from": from, "age": UNSEEN, "color": HudStyle.IMPULSE})
	pushed.emit(from)


func update(delta: float) -> void:
	_marker_age = _older(_marker_age, delta)
	for n in _numbers:
		n.age = _older(n.age, delta)
	for a in _arcs:
		a.age = _older(a.age, delta)
	_numbers = _numbers.filter(func(n: Dictionary) -> bool: return n.age < NUMBER_TIME)
	_arcs = _arcs.filter(func(a: Dictionary) -> bool: return a.age < ARC_TIME)
	var busy := _marker_shows() or not _numbers.is_empty() or not _arcs.is_empty()
	if busy or _drawn:
		queue_redraw()
	_drawn = busy


func _older(age: float, delta: float) -> float:
	return 0.0 if age < 0.0 else age + delta


func _marker(kind: Marker) -> void:
	_marker_age = UNSEEN
	_marker_kind = kind


func _marker_shows() -> bool:
	return _marker_age < MARKER_HOLD[_marker_kind] + MARKER_FADE[_marker_kind]


func _number(pos: Vector3, text: String, big: bool) -> void:
	var color := HudStyle.TEXT if big else HudStyle.TEXT_DIM.lerp(HudStyle.TEXT, 0.6)
	var spread := randf_range(-NUMBER_SPREAD, NUMBER_SPREAD)
	var head := pos + Vector3.UP * NUMBER_HEAD_HEIGHT
	_numbers.append({"pos": head, "text": text, "color": color, "big": big, "age": UNSEEN, "spread": spread})


func _draw() -> void:
	var centre := size * 0.5
	if _marker_shows():
		_draw_marker(centre)
	for n in _numbers:
		_draw_number(n)
	for a in _arcs:
		_draw_arc(centre, a)


func _draw_marker(centre: Vector2) -> void:
	var wider := MARKER_WIDER[_marker_kind] * (1.0 - FeelEase.out_cubic(_marker_age / MARKER_SNAP_TIME))
	var scale_now := MARKER_SCALE[_marker_kind] * (1.0 + wider)
	var width := MARKER_WIDTH[_marker_kind]
	var color := HudStyle.DANGER if _marker_kind == Marker.KO else Color.WHITE
	color.a = FeelEase.hold_fade(_marker_age, MARKER_HOLD[_marker_kind], MARKER_FADE[_marker_kind])
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var dir := corner.normalized()
		var from := centre + dir * MARKER_GAP * scale_now
		var to := centre + dir * (MARKER_GAP + MARKER_LENGTH) * scale_now
		draw_line(from + Vector2(0, 1), to + Vector2(0, 1), Color(HudStyle.SHADOW, color.a * 0.5), width, true)
		draw_line(from, to, color, width, true)


# Where a number's baseline is now: over the hit player, further up as it ages.
func _number_place(n: Dictionary) -> Vector2:
	var pos: Vector3 = n.pos
	var screen := camera.unproject_position(pos) / get_global_transform().get_scale()  # HudScale
	screen = screen.clamp(Vector2(NUMBER_EDGE, size.y * NUMBER_TOP), size - Vector2.ONE * NUMBER_EDGE)
	return screen + Vector2(n.spread, -NUMBER_RISE * FeelEase.out_cubic(n.age / NUMBER_TIME))


func _draw_number(n: Dictionary) -> void:
	var pos: Vector3 = n.pos
	if camera.is_position_behind(pos):
		return
	var screen := _number_place(n)
	var font_size := NUMBER_SIZE + (4 if n.big else 0)
	var color: Color = n.color
	color.a = FeelEase.hold_fade(n.age, NUMBER_HOLD, NUMBER_TIME - NUMBER_HOLD)
	HudStyle.draw_text(self, n.text, screen.x, screen.y, font_size, color, HudStyle.SEMIBOLD, NUMBER_SPACING)


## Screen angle of the arc for a hit from `from`; straight ahead is the top of the screen (-PI / 2), growing
## clockwise. By the body's turn alone: the camera also looks up and down, which near its limits would
## put someone right in front of you behind you.
func arc_angle(from: Vector3) -> float:
	var local := me.global_basis.inverse() * (from - me.global_position)
	return atan2(local.x, -local.z) - PI * 0.5


func _draw_arc(centre: Vector2, a: Dictionary) -> void:
	var from: Vector3 = a.from
	if Vector2(from.x - me.global_position.x, from.z - me.global_position.z).length() < 0.01:
		return
	var angle := arc_angle(from)
	var color := Color(a.color as Color, ARC_ALPHA * FeelEase.hold_fade(a.age, ARC_HOLD, ARC_TIME - ARC_HOLD))
	var radius := ARC_RADIUS + ARC_SETTLE * (1.0 - FeelEase.out_cubic(a.age / ARC_SETTLE_TIME))
	draw_arc(centre, radius, angle - ARC_HALF_ANGLE, angle + ARC_HALF_ANGLE, 24, color, ARC_WIDTH, true)
