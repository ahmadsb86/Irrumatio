class_name DebugHud
extends RefCounted

## Stats under the minimap, top left, in small spaced capitals, no panel: FPS with the 1% low,
## ping to the host (or HOST when this peer is the server) and how many
## players are in; a value turns amber or red only when it is poor. Local only: created
## for the player this peer controls; it only reads, never sends anything.

const FRAME_BUFFER_SIZE := 1000
const REFRESH_EVERY_FRAMES := 30
## Below the minimap.
const GAP := 6.0
const FONT_SIZE := 10
const GOOD_FPS := 100
const OK_FPS := 50
const GOOD_PING_MS := 60
const OK_PING_MS := 120
const HOST_PEER := 1

var rows: VBoxContainer
var fps_label: Label
var net_label: Label
var _frame_counter := 0
var _frame_times: Array[float] = []


func _init(hud: CanvasLayer) -> void:
	rows = VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.position = Minimap.MARGIN + Vector2(0, Minimap.PANEL_SIZE.y + GAP)
	rows.add_theme_constant_override("separation", 2)
	hud.add_child(rows)
	fps_label = HudStyle.caps(FONT_SIZE)
	rows.add_child(fps_label)
	net_label = HudStyle.caps(FONT_SIZE)
	rows.add_child(net_label)


## Call once per rendered frame.
func update(delta: float, tree: SceneTree) -> void:
	_frame_times.append(delta)
	_frame_counter += 1
	if _frame_counter < REFRESH_EVERY_FRAMES:
		return
	_frame_counter = 0
	if _frame_times.size() > FRAME_BUFFER_SIZE:
		_frame_times = _frame_times.slice(_frame_times.size() - FRAME_BUFFER_SIZE)

	var sorted := _frame_times.duplicate()
	sorted.sort()
	sorted.reverse()
	var count_1pct := maxi(1, int(sorted.size() * 0.01))
	var sum_1pct := 0.0
	for i in range(count_1pct):
		sum_1pct += sorted[i]
	var fps := roundi(1.0 / delta)
	var low := roundi(count_1pct / sum_1pct)
	fps_label.text = "%d FPS   1%% LOW %d" % [fps, low]
	fps_label.add_theme_color_override("font_color", _grade(fps, GOOD_FPS, OK_FPS, true))

	var players := tree.get_nodes_in_group("players").size()
	var ping := _ping_ms(tree)
	var ping_text := "HOST" if ping < 0 else "PING %d MS" % ping
	net_label.text = "%s   %d PLAYER%s" % [ping_text, players, "" if players == 1 else "S"]
	var ping_color := HudStyle.TEXT_DIM if ping < 0 else _grade(ping, GOOD_PING_MS, OK_PING_MS, false)
	net_label.add_theme_color_override("font_color", ping_color)


## Round trip to the host in ms, or -1 on the host itself (or offline).
static func _ping_ms(tree: SceneTree) -> int:
	var api := tree.get_multiplayer()
	if api.is_server():
		return -1
	var enet := api.multiplayer_peer as ENetMultiplayerPeer
	if enet == null:
		return -1
	var host := enet.get_peer(HOST_PEER)
	if host == null:
		return -1
	return roundi(host.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))


## Quiet when good, amber when OK, red otherwise.
static func _grade(value: int, good: int, ok: int, higher_is_better: bool) -> Color:
	var score := value if higher_is_better else -value
	if score >= (good if higher_is_better else -good):
		return HudStyle.TEXT_DIM
	if score >= (ok if higher_is_better else -ok):
		return HudStyle.WARN
	return HudStyle.DANGER
