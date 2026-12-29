class_name HitFeedback
extends Control

## Combat feedback round the crosshair: a hit marker when your hit lands (red
## and bigger for a knockout), damage numbers that float up from the player
## you hit, and an arc pointing where a hit on you came from (red, purple
## for a heavy hit, blue for an impulse grenade's push). Owning peer only; fed by CombatWatcher's signals.

const MARKER_GAP := 6.0
const MARKER_LENGTH := 7.0
const MARKER_WIDTH := 1.5
const MARKER_TIME := 0.35
const KILL_MARKER_TIME := 0.7
const KILL_MARKER_SCALE := 1.4
const POP_SCALE := 0.35

const NUMBER_TIME := 0.9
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
const ARC_TIME := 1.2

var camera: Camera3D
## The local player: its stun_heavy (set with the hit, before the health
## drop arrives) tells whether a hit on it was heavy.
var me: Player
## Time.get_ticks_msec() of the last impulse push on this player; -1 before any.
var last_impulse_ms := -1
var _marker_age := INF
var _marker_time := MARKER_TIME
var _marker_kill := false
## Each: {pos: Vector3, text: String, color: Color, big: bool, age: float}
var _numbers: Array[Dictionary] = []
## Each: {from: Vector3, age: float, color: Color}
var _arcs: Array[Dictionary] = []


func _init(p_me: Player) -> void:
	me = p_me
	camera = p_me.camera
	name = "HitFeedback"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func on_opponent_hurt(target: Player, amount: float, mine: bool) -> void:
	if not mine:
		return
	_marker(false)
	_number(target.global_position, "-%d" % roundi(amount), amount >= BIG_HIT)


func on_opponent_down(_target: Player, _fell: bool, mine: bool) -> void:
	if not mine:
		return
	_marker(true)  # the KO diamond names them


func on_self_hurt(_amount: float, from: Vector3) -> void:
	_arcs.append({"from": from, "age": 0.0, "color": StunIndicator.stun_color(me.stun_heavy)})


## An impulse grenade that went off at `from` pushed this player (no damage).
func on_impulse(from: Vector3) -> void:
	last_impulse_ms = Time.get_ticks_msec()
	_arcs.append({"from": from, "age": 0.0, "color": HudStyle.IMPULSE})


func update(delta: float) -> void:
	_marker_age += delta
	for n in _numbers:
		n.age += delta
	for a in _arcs:
		a.age += delta
	_numbers = _numbers.filter(func(n: Dictionary) -> bool: return n.age < NUMBER_TIME)
	_arcs = _arcs.filter(func(a: Dictionary) -> bool: return a.age < ARC_TIME)
	if _marker_age < _marker_time or not _numbers.is_empty() or not _arcs.is_empty():
		queue_redraw()
	elif _marker_age < _marker_time + 0.1:
		queue_redraw()  # one last frame to clear


func _marker(kill: bool) -> void:
	_marker_age = 0.0
	_marker_kill = kill
	_marker_time = KILL_MARKER_TIME if kill else MARKER_TIME


func _number(pos: Vector3, text: String, big: bool) -> void:
	var color := HudStyle.TEXT if big else HudStyle.TEXT_DIM.lerp(HudStyle.TEXT, 0.6)
	var spread := randf_range(-NUMBER_SPREAD, NUMBER_SPREAD)
	var head := pos + Vector3.UP * NUMBER_HEAD_HEIGHT
	_numbers.append({"pos": head, "text": text, "color": color, "big": big, "age": 0.0, "spread": spread})


func _draw() -> void:
	var centre := size * 0.5
	if _marker_age < _marker_time:
		_draw_marker(centre)
	for n in _numbers:
		_draw_number(n)
	for a in _arcs:
		_draw_arc(centre, a)


func _draw_marker(centre: Vector2) -> void:
	var t := _marker_age / _marker_time
	var scale_now := lerpf(1.0 + POP_SCALE, 1.0, minf(t * 4.0, 1.0))
	if _marker_kill:
		scale_now *= KILL_MARKER_SCALE
	var color := HudStyle.DANGER if _marker_kill else Color.WHITE
	color.a = 1.0 - t * t
	for corner: Vector2 in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var dir := corner.normalized()
		var from := centre + dir * MARKER_GAP * scale_now
		var to := centre + dir * (MARKER_GAP + MARKER_LENGTH) * scale_now
		draw_line(from + Vector2(0, 1), to + Vector2(0, 1), Color(HudStyle.SHADOW, color.a * 0.5), MARKER_WIDTH, true)
		draw_line(from, to, color, MARKER_WIDTH, true)


func _draw_number(n: Dictionary) -> void:
	var pos: Vector3 = n.pos
	if camera.is_position_behind(pos):
		return
	var t: float = n.age / NUMBER_TIME
	var screen := camera.unproject_position(pos) / get_global_transform().get_scale()  # HudScale
	screen = screen.clamp(Vector2(NUMBER_EDGE, size.y * NUMBER_TOP), size - Vector2.ONE * NUMBER_EDGE)
	screen += Vector2(n.spread, -NUMBER_RISE * t)
	var font_size := NUMBER_SIZE + (4 if n.big else 0)
	var color: Color = n.color
	color.a = minf(t * 10.0, 1.0) * (1.0 - pow(t, 3.0))
	HudStyle.draw_text(self, n.text, screen.x, screen.y, font_size, color, HudStyle.SEMIBOLD, NUMBER_SPACING)


func _draw_arc(centre: Vector2, a: Dictionary) -> void:
	var from: Vector3 = a.from
	var local := camera.global_basis.inverse() * (from - camera.global_position)
	if Vector2(local.x, local.z).length() < 0.01:
		return
	# 0 = straight ahead (top of the screen), growing clockwise.
	var angle := atan2(local.x, -local.z) - PI * 0.5
	var t: float = a.age / ARC_TIME
	var color := Color(a.color as Color, 0.85 * (1.0 - t))
	var radius := ARC_RADIUS + 12.0 * t
	draw_arc(centre, radius, angle - ARC_HALF_ANGLE, angle + ARC_HALF_ANGLE, 24, color, ARC_WIDTH, true)
