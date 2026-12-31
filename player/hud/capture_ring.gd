class_name CaptureRing
extends Control

## Beside an opponent's teleporter: the key that captures it, under the crosshair, and
## while it is held a ring of ticks round the crosshair that fills up in mint. Without words.
## Owning peer only; it only reads.

const TICK_COUNT := 40
const INNER_RADIUS := 56.0
const OUTER_RADIUS := 66.0
const TICK_WIDTH := 2.0
const TO_COME := Color(0.93, 0.94, 0.92, 0.2)
const FILLED_ALPHA := 0.9
const KEY_Y := 84.0
const FADE_TIME := 0.12

## 0..1 of the capture done.
var _done := 0.0
## 0 = hidden, 1 = fully shown: the key, the ring.
var _key_shown := 0.0
var _ring_shown := 0.0


func _init() -> void:
	name = "CaptureRing"
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false


## Call once per frame.
func update(me: Player, delta: float) -> void:
	var capturing := me.capture_cell != TeleportPiece.NOWHERE
	if capturing:
		_done = clampf(me.capture_time / TeleportRules.CAPTURE_TIME, 0.0, 1.0)
	_ring_shown = move_toward(_ring_shown, float(capturing), delta / FADE_TIME)
	_key_shown = move_toward(_key_shown, float(capturing or _can_capture(me)), delta / FADE_TIME)
	visible = _key_shown > 0.0 or _ring_shown > 0.0
	if visible:
		queue_redraw()


static func _can_capture(me: Player) -> bool:
	if me.movement.respawn_left > 0.0 or me.is_stunned():
		return false
	var team := SeedLayout.team_of(str(me.name).to_int())
	var pieces := TeleportWorld.of(me.get_tree()).all()
	return TeleportRules.capture_target(pieces, team, me.global_position) != null


func _draw() -> void:
	var centre := size * 0.5
	var press := Keybinds.event_for(Keybinds.bound(PlayerInput.CAPTURE_KEY))
	self_modulate.a = maxf(_key_shown, _ring_shown)
	KeyGlyph.draw(self, press, centre + Vector2(-KeyGlyph.width(press) * 0.5, KEY_Y))
	if _ring_shown <= 0.0:
		return
	var filled := floori(_done * TICK_COUNT)
	for i in TICK_COUNT:
		var angle := TAU * float(i) / TICK_COUNT - PI * 0.5  # clockwise from the top
		var dir := Vector2(cos(angle), sin(angle))
		var color := Color(HudStyle.ACCENT, FILLED_ALPHA) if i < filled else TO_COME
		color.a *= _ring_shown
		draw_line(centre + dir * INNER_RADIUS, centre + dir * OUTER_RADIUS, color, TICK_WIDTH, true)
