class_name GameSession
extends Node

## Getting into and out of a game: the main menu, hosting, joining, and leaving
## back to the menu. One per machine, made by Main, which it asks to add and
## remove the players (host only). It sends no RPCs. Leaving loads the
## main scene again, so every game starts from the same clean state.

## Everything of a game that lives under /root rather than in the main scene.
const LEFTOVERS: Array[String] = [
	TeleportView.NODE_NAME,
	MatchView.NODE_NAME,
	TeleportWorld.NODE_NAME,
	MatchState.NODE_NAME,
	BuildWorld.NODE_NAME,
]
const CONNECTING := "Connecting"
const FAILED := "Failed"
const PORT_TAKEN := "Port in use"
const DISCONNECTED := "Disconnected"

## Shown by the next menu: why the last game ended.
static var _parting_word := ""
## The launch flags count once, not again after leaving a game.
static var launched := false

var port := Connection.DEFAULT_PORT
var menu: MainMenu
var pause: PauseMenu
var _backdrop: MenuBackdrop
var _main: Node
var _leaving := false
## Counts join attempts, so an old one's timeout can't end a newer one.
var _attempt := 0


func _init(main: Node) -> void:
	name = "GameSession"
	_main = main


func _ready() -> void:
	multiplayer.connected_to_server.connect(_on_joined)
	multiplayer.connection_failed.connect(_on_join_failed)
	multiplayer.server_disconnected.connect(leave.bind(DISCONNECTED))
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)


func show_menu() -> void:
	_backdrop = MenuBackdrop.new()
	add_child(_backdrop)
	menu = MainMenu.new()
	menu.show_status(_parting_word, true)
	_parting_word = ""
	menu.host_pressed.connect(_on_host_pressed)
	menu.join_pressed.connect(_on_join_pressed)
	menu.cancel_pressed.connect(_on_cancel_pressed)
	add_child(menu)


## Starts hosting. False when the port is taken.
func host() -> bool:
	var peer := Connection.host(port)
	if peer == null:
		return false
	multiplayer.multiplayer_peer = peer
	_enter_game()
	_main.call("add_player_character", SeedLayout.HOST_PEER)
	return true


## Starts joining; the game begins once the host answers. False for a bad address.
func join(address: String) -> bool:
	var peer := Connection.join(address, port)
	if peer == null:
		return false
	multiplayer.multiplayer_peer = peer
	_attempt += 1
	_give_up_later(_attempt)
	return true


## Ends the game on this machine and goes back to the menu, which shows `word`.
func leave(word := "") -> void:
	if _leaving:
		return
	_leaving = true
	_parting_word = word
	_tear_down.call_deferred()  # never from inside a network or button signal


func _tear_down() -> void:
	_drop_peer()
	for player: Node in get_tree().get_nodes_in_group("players"):
		player.free()
	for leftover in LEFTOVERS:
		var node := get_tree().root.get_node_or_null(leftover)
		if node:
			node.free()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().reload_current_scene()


func _drop_peer() -> void:
	var peer := multiplayer.multiplayer_peer
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	if peer:
		peer.close()


func _enter_game() -> void:
	if menu:
		menu.queue_free()
		menu = null
	if _backdrop:
		_backdrop.free()  # at once: its pieces must not be there when the players arrive
		_backdrop = null
	pause = PauseMenu.new()
	pause.leave_pressed.connect(leave)
	add_child(pause)


func _on_host_pressed() -> void:
	if not host():
		menu.show_status(PORT_TAKEN, true)
		return
	var addresses := HostAddress.new(port)
	add_child(addresses)
	pause.addresses = addresses
	addresses.open_to_internet()
	pause.open()  # so there is something to send to a friend


func _on_join_pressed(address: String) -> void:
	if not join(address):
		menu.show_status(FAILED, true)
		return
	Settings.address = address
	Settings.save()
	menu.show_status(CONNECTING, false, true)


func _on_cancel_pressed() -> void:
	_attempt += 1
	_drop_peer()
	menu.show_status("")


func _give_up_later(attempt: int) -> void:
	await get_tree().create_timer(Connection.JOIN_TIMEOUT).timeout
	if attempt == _attempt and pause == null:
		_on_join_failed()


func _on_joined() -> void:
	_enter_game()


func _on_join_failed() -> void:
	_attempt += 1
	_drop_peer.call_deferred()
	if menu:
		menu.show_status(FAILED, true)


func _on_peer_connected(id: int) -> void:
	if multiplayer.is_server():
		_main.call("add_player_character", id)
		if multiplayer.get_peers().size() == 1:
			_call_host_back()


## The match is about to start: the host may still be in the menu it copied an
## address from, or in another window, sending it. The shop takes the mouse next.
func _call_host_back() -> void:
	if pause:
		pause.close(true)
	if not get_window().has_focus():
		get_window().request_attention()


func _on_peer_disconnected(id: int) -> void:
	if multiplayer.is_server() and not _leaving:
		_main.call("remove_player_character", id)
