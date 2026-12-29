class_name DebugHud
extends RefCounted

## Frame rate and ping under the minimap, top left. Each shows only while it is poor (amber,
## then red); TOGGLE_KEY shows both all the time. Local only: created for the
## player this peer controls; it only reads, never sends anything.

const TOGGLE_KEY := KEY_F3
const REFRESH_TIME := 0.5
## The first seconds are loading, not the game's real frame rate.
const WARM_UP := 3.0
## Below the minimap.
const GAP := 6.0
const FONT_SIZE := 12
const OK_FPS := 50
const POOR_FPS := 30
const OK_PING_MS := 120
const POOR_PING_MS := 200
const HOST_PEER := 1

var rows: VBoxContainer
var fps_label: Label
var ping_label: Label
var always := false
var _toggle_held := false
var _age := 0.0
var _next_refresh := 0.0


func _init(hud: Node) -> void:
	rows = VBoxContainer.new()
	rows.mouse_filter = Control.MOUSE_FILTER_IGNORE
	rows.position = Minimap.MARGIN + Vector2(0, Minimap.PANEL_SIZE.y + GAP)
	rows.add_theme_constant_override("separation", 2)
	hud.add_child(rows)
	fps_label = HudStyle.small(FONT_SIZE)
	ping_label = HudStyle.small(FONT_SIZE)
	for label: Label in [fps_label, ping_label]:
		label.visible = false
		rows.add_child(label)


## Call once per rendered frame.
func update(delta: float, tree: SceneTree) -> void:
	_age += delta
	var held := Input.is_key_pressed(TOGGLE_KEY)
	if held and not _toggle_held:
		always = not always
		_next_refresh = 0.0
	_toggle_held = held
	if _age < _next_refresh:
		return
	_next_refresh = _age + REFRESH_TIME
	var fps := roundi(Engine.get_frames_per_second())
	var ping := _ping_ms(tree)
	var settled := _age > WARM_UP
	fps_label.text = "%d fps" % fps
	fps_label.visible = always or (settled and fps < OK_FPS)
	fps_label.add_theme_color_override("font_color", grade(fps < OK_FPS, fps < POOR_FPS))
	ping_label.text = "%d ms" % ping
	ping_label.visible = ping >= 0 and (always or (settled and ping > OK_PING_MS))
	ping_label.add_theme_color_override("font_color", grade(ping > OK_PING_MS, ping > POOR_PING_MS))


## Quiet when good, amber when not, red when poor.
static func grade(not_ok: bool, poor: bool) -> Color:
	if poor:
		return HudStyle.DANGER
	return HudStyle.WARN if not_ok else HudStyle.TEXT_DIM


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
