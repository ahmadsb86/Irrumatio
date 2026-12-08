class_name CombatFeed
extends Control

## Top-right feed of what just happened (hits, knockouts, falls, joins): flat
## rows with a coloured edge that slide in and fade after a few seconds, plus a
## centre banner (spaced capitals over a line that draws out) for your own
## knockouts and respawns. Owning peer only; fed by CombatWatcher's signals.

const MAX_LINES := 5
const LINE_TIME := 5.0
const FADE_TIME := 0.5
const SLIDE_TIME := 0.25
const SLIDE_FROM := 80.0
const LINE_HEIGHT := 26.0
const MARGIN := Vector2(18, 18)
const FONT_SIZE := 13
const EDGE_WIDTH := 2
const BANNER_TIME := 1.8
const BANNER_Y := 0.26
const BANNER_SIZE := 30
const BANNER_SPACING := 10
const BANNER_LINE := Vector2(320, 1)

var me: Player
var _lines: Array[PanelContainer] = []
var _banner: Label
var _banner_sub: Label
var _banner_line: ColorRect
var _banner_tween: Tween


func _init(p_me: Player) -> void:
	me = p_me
	name = "CombatFeed"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_banner = HudStyle.label(BANNER_SIZE, HudStyle.TEXT, HudStyle.LIGHT, BANNER_SPACING)
	_banner.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_banner.modulate.a = 0.0
	add_child(_banner)
	_banner_line = ColorRect.new()
	_banner_line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_banner_line.modulate.a = 0.0
	add_child(_banner_line)
	_banner_sub = HudStyle.caps(11)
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
		_show_banner("KNOCKOUT", _name(target).to_upper(), HudStyle.ACCENT)
	else:
		_add("%s was knocked out" % _name(target), HudStyle.TEXT)


func on_self_down(fell: bool) -> void:
	if fell:
		_add("You fell off the map", HudStyle.DANGER)
		_show_banner("FELL OFF", "BACK AT SPAWN WITH YOUR BAT", HudStyle.DANGER)
	else:
		_add("You were knocked out", HudStyle.DANGER)
		_show_banner("KNOCKED OUT", "BACK AT SPAWN WITH YOUR BAT", HudStyle.DANGER)


func on_player_joined(player: Player) -> void:
	_add("%s joined" % _name(player), HudStyle.GOOD)


func on_player_left(player_name: String) -> void:
	_add("%s left" % player_name, HudStyle.TEXT_DIM)


func _name(player: Player) -> String:
	return HudStyle.player_name(player, me)


func _add(text: String, color: Color) -> void:
	var line := HudStyle.panel()
	var box := HudStyle.panel_box(color)
	box.set_border_width_all(0)
	box.border_width_right = EDGE_WIDTH
	line.add_theme_stylebox_override("panel", box)
	var label := HudStyle.label(FONT_SIZE, HudStyle.TEXT_DIM if color == HudStyle.TEXT_DIM else HudStyle.TEXT)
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
	var top := size.y * BANNER_Y
	_banner.size = Vector2(size.x, 40)
	_banner.position = Vector2(0, top)
	_banner_line.size = BANNER_LINE
	_banner_line.position = Vector2((size.x - BANNER_LINE.x) * 0.5, top + 44)
	_banner_line.pivot_offset = BANNER_LINE * 0.5
	_banner_sub.size = Vector2(size.x, 16)
	_banner_sub.position = Vector2(0, top + 52)


func _show_banner(title: String, sub: String, color: Color) -> void:
	_banner.text = title
	_banner_line.color = color
	_banner_sub.text = sub
	if _banner_tween:
		_banner_tween.kill()
	_banner.modulate.a = 0.0
	_banner_sub.modulate.a = 0.0
	_banner_line.modulate.a = 1.0
	_banner_line.scale = Vector2(0.0, 1.0)
	_banner.position.y = size.y * BANNER_Y + 6.0
	_banner_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_banner_tween.tween_property(_banner_line, "scale:x", 1.0, 0.35)
	_banner_tween.tween_property(_banner, "modulate:a", 1.0, 0.25)
	_banner_tween.tween_property(_banner, "position:y", size.y * BANNER_Y, 0.25)
	_banner_tween.tween_property(_banner_sub, "modulate:a", 1.0, 0.25).set_delay(0.15)
	_banner_tween.chain().tween_interval(BANNER_TIME)
	_banner_tween.chain().tween_property(_banner, "modulate:a", 0.0, FADE_TIME)
	_banner_tween.parallel().tween_property(_banner_sub, "modulate:a", 0.0, FADE_TIME)
	_banner_tween.parallel().tween_property(_banner_line, "modulate:a", 0.0, FADE_TIME)
