class_name PauseMenu
extends CanvasLayer

## Escape during a game: the settings in tabs (_tabs), resume and leave, over the blurred
## game, which goes on behind it. The minimap shows beside the menu. One per machine, made by
## Main, which does the leaving; PlayerInput opens and closes it.

signal leave_pressed

const GROUP := "pause_menu"
const WIDTH := 340.0
## The same for every tab, so nothing moves from one to the next.
const PAGE_HEIGHT := 360.0
const TOP_LAYER := 50
const MAIN := "Main"

## Host only, else null.
var addresses: HostAddress:
	set(value):
		addresses = value
		if value:
			value.changed.connect(_on_addresses_changed)
var _root: Control
var _page: ScrollContainer
var _tab := MAIN
## The HUD, with its own minimap, is hidden while this is open.
var _map: Minimap


## This machine's pause menu, or null (tests, replays).
static func of(tree: SceneTree) -> PauseMenu:
	return tree.get_first_node_in_group(GROUP) as PauseMenu


static func is_open_in(tree: SceneTree) -> bool:
	var menu := of(tree)
	return menu != null and menu.visible


func _init() -> void:
	name = "PauseMenu"
	layer = TOP_LAYER
	visible = false
	add_to_group(GROUP)


func _ready() -> void:
	_root = HudScale.new()
	add_child(_root)
	_root.resized.connect(_build)


func _process(delta: float) -> void:
	var player := _local_player() if visible else null
	if player and is_instance_valid(_map):
		_map.show()
		_map.update(player, delta)


func toggle() -> void:
	if visible:
		_resume()
	else:
		open()


func open() -> void:
	visible = true
	_build()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE


## `keep_mouse`: something else on screen (the shop) still needs it.
func close(keep_mouse := false) -> void:
	if not visible:
		return
	visible = false
	Settings.save()
	SoundSettings.save()
	if not keep_mouse:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


func _build() -> void:
	if not visible or not is_node_ready():
		return
	for child in _root.get_children():
		child.queue_free()
	var unit := MenuKit.unit_for(_root.size)
	_root.add_child(MenuBlur.fresh_copy())
	_root.add_child(MenuBlur.new())
	_root.add_child(MenuBlur.fresh_copy())  # so the minimap's glass shows the blurred game
	_map = Minimap.new()
	_map.hide()  # until there is a player to show it for
	_root.add_child(_map)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(centre)
	var column := MenuKit.column(WIDTH, unit)
	centre.add_child(column)
	column.add_child(MenuKit.tab_bar(_tabs().keys(), _tab, unit, _show_tab))
	_page = MenuKit.page(PAGE_HEIGHT, unit)
	column.add_child(_page)
	_show_tab(_tab)
	var resume := MenuKit.button("Resume", unit)
	resume.pressed.connect(_resume)
	var leave := MenuKit.button("Leave", unit)
	leave.pressed.connect(leave_pressed.emit)
	column.add_child(MenuKit.pair(resume, leave, unit))


## Every tab's name and what fills it: `func(column: VBoxContainer, unit: float) -> void`.
## A page longer than PAGE_HEIGHT scrolls.
func _tabs() -> Dictionary[String, Callable]:
	return {
		MAIN: MainTab.fill.bind(addresses),
		"Video": VideoTab.fill,
		"Audio": AudioTab.fill,
		"Keybinds": KeybindsTab.fill,
	}


func _show_tab(tab: String) -> void:
	_tab = tab
	for child in _page.get_children():
		_page.remove_child(child)
		child.queue_free()
	_page.scroll_vertical = 0
	var unit := MenuKit.unit_for(_root.size)
	var column := MenuKit.column(0.0, unit)
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_page.add_child(column)
	_tabs()[tab].call(column, unit)


# Only the main tab shows them.
func _on_addresses_changed() -> void:
	if visible and is_instance_valid(_page) and _tab == MAIN:
		_show_tab(MAIN)


func _resume() -> void:
	var player := _local_player()
	close(player != null and player.player_hud.shop.is_open())


# The one with a HUD.
func _local_player() -> Player:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if (node as Player).player_hud != null:
			return node as Player
	return null
