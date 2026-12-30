class_name PauseMenu
extends CanvasLayer

## Escape during a game: the host's addresses (a click copies one), mouse sensitivity,
## volumes, frame rate limit, the minimap's size and zoom (it shows beside the menu), vsync,
## camera shake, graphics, fullscreen, leave. The game goes on behind it. One per machine,
## made by Main, which does the leaving; PlayerInput opens and closes it.

signal leave_pressed

const GROUP := "pause_menu"
const WIDTH := 340.0
## Two buttons on one line.
const GAP := 10.0
const HALF := (WIDTH - GAP) / 2.0
const SCRIM := Color(0.0, 0.0, 0.0, 0.5)
const TOP_LAYER := 50
const COPIED_TIME := 1.0

## Host only, else null.
var addresses: HostAddress:
	set(value):
		addresses = value
		if value:
			value.changed.connect(_build)
var _root: Control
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
	var scrim := ColorRect.new()
	scrim.color = SCRIM
	scrim.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(scrim)
	_map = Minimap.new()
	_map.hide()  # until there is a player to show it for
	_root.add_child(_map)
	var centre := CenterContainer.new()
	centre.set_anchors_preset(Control.PRESET_FULL_RECT)
	_root.add_child(centre)
	var column := MenuKit.column(WIDTH, unit)
	centre.add_child(column)
	if addresses:
		for row in addresses.rows():
			_add_address(column, row[0], row[1], unit)
	var slider := MenuKit.slider(Settings.MIN_SENSITIVITY, Settings.MAX_SENSITIVITY, Settings.sensitivity, unit)
	var now := "%.2f" % Settings.sensitivity
	column.add_child(MenuKit.slider_row("Sensitivity", slider, now, unit, _on_sensitivity))
	_add_volume(column, "Volume", SoundSettings.ALL, unit)
	_add_volume(column, "Music", SoundSettings.MUSIC, unit)
	_add_volume(column, "Effects", SoundSettings.EFFECTS, unit)
	_add_frame_rate(column, unit)
	_add_map(column, unit)
	_add_view(column, unit)
	var resume := MenuKit.button("Resume", unit)
	resume.pressed.connect(_resume)
	var leave := MenuKit.button("Leave", unit)
	leave.pressed.connect(leave_pressed.emit)
	_add_pair(column, resume, leave, unit)


func _add_volume(column: VBoxContainer, text: String, kind: String, unit: float) -> void:
	var slider := MenuKit.slider(0.0, 1.0, SoundSettings.volume(kind), unit)
	var changed := func(value: float) -> String:
		SoundSettings.set_volume(kind, value)
		return _percent(value)
	column.add_child(MenuKit.slider_row(text, slider, _percent(slider.value), unit, changed))


func _add_frame_rate(column: VBoxContainer, unit: float) -> void:
	var slider := MenuKit.slider(Settings.MIN_FPS, Settings.NO_FPS_LIMIT, Settings.fps_limit, unit)
	slider.step = Settings.FPS_STEP
	var changed := func(value: float) -> String:
		Settings.set_fps_limit(roundi(value))
		return _fps_text()
	column.add_child(MenuKit.slider_row("Max fps", slider, _fps_text(), unit, changed))


func _add_map(column: VBoxContainer, unit: float) -> void:
	var size := MenuKit.slider(Settings.MIN_MAP_SIZE, Settings.MAX_MAP_SIZE, Settings.map_size, unit)
	var resized := func(value: float) -> String:
		Settings.map_size = value
		return _percent(value)
	column.add_child(MenuKit.slider_row("Map size", size, _percent(Settings.map_size), unit, resized))
	var zoom := MenuKit.slider(1.0, Settings.MAX_MAP_ZOOM, Settings.map_zoom, unit)
	var zoomed := func(value: float) -> String:
		Settings.map_zoom = value
		return _percent(value)
	column.add_child(MenuKit.slider_row("Map zoom", zoom, _percent(Settings.map_zoom), unit, zoomed))


func _fps_text() -> String:
	return "∞" if Settings.fps_limit >= Settings.NO_FPS_LIMIT else str(Settings.fps_limit)


func _add_view(column: VBoxContainer, unit: float) -> void:
	var fullscreen := MenuKit.button("Fullscreen", unit)
	fullscreen.pressed.connect(func() -> void: Settings.toggle_fullscreen(get_window()))
	var vsync := MenuKit.button(_vsync_text(), unit)
	vsync.pressed.connect(
		func() -> void:
			Settings.toggle_vsync()
			vsync.text = _vsync_text().to_upper()
	)
	var shake := MenuKit.button(_shake_text(), unit)
	shake.pressed.connect(
		func() -> void:
			Settings.toggle_shake()
			shake.text = _shake_text().to_upper()
	)
	var look := MenuKit.button(_look_text(), unit)
	look.pressed.connect(
		func() -> void:
			Settings.next_look()
			look.text = _look_text().to_upper()
			vsync.text = _vsync_text().to_upper()
	)
	_add_pair(column, fullscreen, vsync, unit)
	column.add_child(shake)
	column.add_child(look)


func _vsync_text() -> String:
	return "Vsync on" if Settings.vsync else "Vsync off"


# What was picked, and that it waits for the next launch.
func _look_text() -> String:
	var text := "Graphics %s" % (Settings.Look.find_key(Settings.look) as String).to_lower()
	return text + (" · restart" if Settings.look != Settings.look_now else "")


func _shake_text() -> String:
	return "Camera shake on" if FeelCamera.shake_on else "Camera shake off"


func _percent(value: float) -> String:
	return str(roundi(value * 100.0))


func _on_sensitivity(value: float) -> String:
	Settings.sensitivity = value
	return "%.2f" % value


func _resume() -> void:
	var player := _local_player()
	close(player != null and player.player_hud.shop.is_open())


# The one with a HUD.
func _local_player() -> Player:
	for node: Node in get_tree().get_nodes_in_group("players"):
		if (node as Player).player_hud != null:
			return node as Player
	return null


func _add_address(column: VBoxContainer, kind: String, address: String, unit: float) -> void:
	column.add_child(MenuKit.label(kind, unit))
	var shown := address
	if address.is_empty():
		shown = "···" if addresses.internet == HostAddress.Internet.ASKING else "Unavailable"
	var button := MenuKit.button(shown, unit)
	button.disabled = address.is_empty()
	button.pressed.connect(_copy.bind(button, address))
	column.add_child(button)


func _copy(button: Button, address: String) -> void:
	DisplayServer.clipboard_set(address)
	button.text = "COPIED"
	await get_tree().create_timer(COPIED_TIME).timeout
	if is_instance_valid(button):
		button.text = address


# Side by side, so a host with many addresses still has it all on screen.
func _add_pair(column: VBoxContainer, left: Button, right: Button, unit: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(GAP * unit))
	column.add_child(row)
	for button: Button in [left, right]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.x = roundf(HALF * unit)
		row.add_child(button)
