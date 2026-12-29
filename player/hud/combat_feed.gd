class_name CombatFeed
extends Control

## Top-right feed of what you may have missed (others falling, joining, leaving or
## knocking each other out): rows that slide in and fade after a few seconds. Your
## own knockouts get the KO diamond (KoBanner) instead, your own deaths nothing.
## Owning peer only; fed by CombatWatcher's signals.

const MAX_LINES := 5
const LINE_TIME := 7.0
const FADE_TIME := 0.5
const SLIDE_TIME := 0.25
const SLIDE_FROM := 80.0
const LINE_HEIGHT := 26.0
const MARGIN := Vector2(18, 18)
const FONT_SIZE := 13

var me: Player
var _lines: Array[PanelContainer] = []
var _ko_banner: KoBanner


func _init(p_me: Player) -> void:
	me = p_me
	name = "CombatFeed"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_preset(Control.PRESET_FULL_RECT)


func _ready() -> void:
	_ko_banner = KoBanner.new()
	add_child(_ko_banner)


func on_opponent_down(target: Player, fell: bool, mine: bool) -> void:
	if fell:
		_add("%s fell" % _name(target), HudStyle.TEXT_DIM)
	elif mine:
		_ko_banner.show_ko(_name(target))
	else:
		_add("%s was knocked out" % _name(target), HudStyle.TEXT)


func on_player_joined(player: Player) -> void:
	_add("%s joined" % _name(player), HudStyle.TEXT)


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
			var glide := line.create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
			glide.tween_property(line, "position", target, SLIDE_TIME)
