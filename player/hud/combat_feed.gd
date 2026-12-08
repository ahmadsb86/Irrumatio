class_name CombatFeed
extends Control

## Top-right feed of what just happened (hits, knockouts, falls, joins), each
## line sliding in and fading after a few seconds, plus a big centre banner
## for your own knockouts and respawns. Owning peer only; fed by
## CombatWatcher's signals.

const MAX_LINES := 5
const LINE_TIME := 5.0
const FADE_TIME := 0.5
const SLIDE_TIME := 0.25
const SLIDE_FROM := 80.0
const LINE_HEIGHT := 30.0
const MARGIN := Vector2(18, 18)
const FONT_SIZE := 15
const BANNER_TIME := 1.8
const BANNER_Y := 0.28

var me: Player
var _lines: Array[PanelContainer] = []
var _banner: Label
var _banner_sub: Label
var _banner_tween: Tween


func _init(p_me: Player) -> void:
	me = p_me
	name = "CombatFeed"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_banner = HudStyle.label(44, HudStyle.TEXT)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0
	add_child(_banner)
	_banner_sub = HudStyle.label(16, HudStyle.TEXT_DIM)
	_banner_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner_sub.modulate.a = 0.0
	add_child(_banner_sub)
	resized.connect(_layout_banner)
	_layout_banner()


func on_opponent_hurt(target: Player, amount: float, mine: bool) -> void:
	if mine:
		_add("You hit %s  -%d" % [_name(target), roundi(amount)], HudStyle.TEXT)


func on_opponent_down(target: Player, fell: bool, mine: bool) -> void:
	if fell:
		_add("%s fell off the map" % _name(target), HudStyle.TEXT_DIM)
	elif mine:
		_add("You knocked out %s" % _name(target), HudStyle.ACCENT)
		_show_banner("KNOCKOUT", _name(target), HudStyle.ACCENT)
	else:
		_add("%s was knocked out" % _name(target), HudStyle.TEXT)


func on_self_down(fell: bool) -> void:
	if fell:
		_add("You fell off the map", HudStyle.DANGER)
		_show_banner("FELL OFF", "Back at spawn with your bat", HudStyle.DANGER)
	else:
		_add("You were knocked out", HudStyle.DANGER)
		_show_banner("KNOCKED OUT", "Back at spawn with your bat", HudStyle.DANGER)


func on_player_joined(player: Player) -> void:
	_add("%s joined" % _name(player), HudStyle.GOOD)


func on_player_left(player_name: String) -> void:
	_add("%s left" % player_name, HudStyle.TEXT_DIM)


func _name(player: Player) -> String:
	return HudStyle.player_name(player, me)


func _add(text: String, color: Color) -> void:
	var line := HudStyle.panel()
	var label := HudStyle.label(FONT_SIZE, color)
	label.text = text
	line.add_child(label)
	add_child(line)
	_lines.push_front(line)
	while _lines.size() > MAX_LINES:
		_lines.pop_back().queue_free()
	line.modulate.a = 0.0
	# Wait a frame so the panel knows its width, then slide in from the right.
	await get_tree().process_frame
	if not is_instance_valid(line):
		return
	_place_lines()
	var target_x := line.position.x
	line.position.x += SLIDE_FROM
	var tween := line.create_tween()
	tween.set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(line, "position:x", target_x, SLIDE_TIME)
	tween.tween_property(line, "modulate:a", 1.0, SLIDE_TIME)
	tween.chain().tween_interval(LINE_TIME)
	tween.chain().tween_property(line, "modulate:a", 0.0, FADE_TIME)
	tween.chain().tween_callback(_remove.bind(line))


func _remove(line: PanelContainer) -> void:
	_lines.erase(line)
	line.queue_free()
	_place_lines()


# Newest line on top; older ones glide down.
func _place_lines() -> void:
	for i in _lines.size():
		var line := _lines[i]
		var target := Vector2(size.x - MARGIN.x - line.size.x, MARGIN.y + i * (LINE_HEIGHT + 4.0))
		if line.modulate.a <= 0.0:
			line.position = target
		else:
			line.create_tween().tween_property(line, "position", target, SLIDE_TIME)


func _layout_banner() -> void:
	_banner.size = Vector2(size.x, 56)
	_banner.position = Vector2(0, size.y * BANNER_Y)
	_banner.pivot_offset = _banner.size * 0.5
	_banner_sub.size = Vector2(size.x, 24)
	_banner_sub.position = Vector2(0, size.y * BANNER_Y + 54)


func _show_banner(title: String, sub: String, color: Color) -> void:
	_banner.text = title
	_banner.add_theme_color_override("font_color", color)
	_banner_sub.text = sub
	if _banner_tween:
		_banner_tween.kill()
	_banner.scale = Vector2.ONE * 1.5
	_banner.modulate.a = 0.0
	_banner_sub.modulate.a = 0.0
	_banner_tween = create_tween().set_parallel().set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner, "scale", Vector2.ONE, 0.3)
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.15)
	_banner_tween.tween_property(_banner_sub, "modulate:a", 1.0, 0.3).set_delay(0.1)
	_banner_tween.chain().tween_interval(BANNER_TIME)
	_banner_tween.chain().tween_property(_banner, "modulate:a", 0.0, FADE_TIME)
	_banner_tween.parallel().tween_property(_banner_sub, "modulate:a", 0.0, FADE_TIME)
