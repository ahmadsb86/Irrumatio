class_name DebugHud
extends RefCounted

## Small stats under the minimap, top left: frame rate with its 1% low, then ping to the
## host (or Host on the host itself) and how many players are in. A line turns amber, then
## red, while it is poor. TOGGLE_KEY hides and shows them. Local only: created for the
## player this peer controls; it only reads, never sends anything.

const TOGGLE_KEY := KEY_F3
const REFRESH_TIME := 0.5
## The 1% low looks back over this many frames.
const FRAME_WINDOW := 1000
const LOW_SHARE := 0.01
const USEC := 1000000.0
## Below the minimap.
const GAP := 6.0
const FONT_SIZE := 12
const OK_FPS := 50
const POOR_FPS := 30
const OK_PING_MS := 120
const POOR_PING_MS := 200
const HOST_PEER := 1

var panel: PanelContainer
var fps_label: Label
var net_label: Label
var _toggle_held := false
## The minimap's size as last placed under it.
var _map_size := 0.0
## The latest frames' lengths in seconds, oldest overwritten first.
var _frames: PackedFloat32Array = []
var _next_frame := 0
var _last_usec := 0
## Since the last refresh.
var _age := 0.0
var _count := 0


func _init(hud: Node) -> void:
	# On glass, or the letters get lost against a bright sky.
	panel = HudStyle.panel()
	_place()
	hud.add_child(panel)
	var rows := VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.add_theme_constant_override("separation", 2)
	panel.add_child(rows)
	fps_label = HudStyle.small(FONT_SIZE)
	net_label = HudStyle.small(FONT_SIZE)
	for label: Label in [fps_label, net_label]:
		rows.add_child(label)


## Call once per rendered frame.
func update(tree: SceneTree) -> void:
	var held := Input.is_key_pressed(TOGGLE_KEY)
	if held and not _toggle_held:
		panel.visible = not panel.visible
	_toggle_held = held
	if _map_size != Settings.map_size:
		_place()
	# The real clock: the frame time the engine hands out is capped after a freeze.
	var now := Time.get_ticks_usec()
	if _last_usec > 0:
		_add_frame((now - _last_usec) / USEC)
	_last_usec = now
	if _age >= REFRESH_TIME:
		_refresh(tree)
		_age = 0.0
		_count = 0


func _place() -> void:
	_map_size = Settings.map_size
	panel.position = Minimap.MARGIN + Vector2(0, Minimap.PANEL_SIZE.y * _map_size + GAP)


func _add_frame(seconds: float) -> void:
	_age += seconds
	_count += 1
	if _frames.size() < FRAME_WINDOW:
		_frames.append(seconds)
		return
	_frames[_next_frame] = seconds
	_next_frame = (_next_frame + 1) % FRAME_WINDOW


func _refresh(tree: SceneTree) -> void:
	var fps := roundi(_count / _age)
	fps_label.text = "%d fps   1%% low %d" % [fps, roundi(low_fps(_frames))]
	_tint(fps_label, grade(fps < OK_FPS, fps < POOR_FPS))
	var ping := _ping_ms(tree)
	var players := tree.get_nodes_in_group("players").size()
	var ping_text := "Host" if ping < 0 else "%d ms" % ping
	net_label.text = "%s   %d player%s" % [ping_text, players, "" if players == 1 else "s"]
	_tint(net_label, grade(ping > OK_PING_MS, ping > POOR_PING_MS))


# An override lays the label out again even when it changes nothing.
func _tint(label: Label, color: Color) -> void:
	if label.get_theme_color("font_color") != color:
		label.add_theme_color_override("font_color", color)


## The frame rate of the slowest 1% of these frames (lengths in seconds).
static func low_fps(frames: PackedFloat32Array) -> float:
	if frames.is_empty():
		return 0.0
	var sorted := frames.duplicate()
	sorted.sort()
	var count := maxi(1, int(sorted.size() * LOW_SHARE))
	var total := 0.0
	for i in count:
		total += sorted[sorted.size() - 1 - i]
	return count / total


## Plain when good, amber when not, red when poor.
static func grade(not_ok: bool, poor: bool) -> Color:
	if poor:
		return HudStyle.DANGER
	return HudStyle.WARN if not_ok else HudStyle.TEXT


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
