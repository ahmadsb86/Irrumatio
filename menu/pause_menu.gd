class_name PauseMenu
extends CanvasLayer

## Escape during a game: the host's addresses (a click copies one), mouse sensitivity,
## volumes, frame rate limit, vsync, camera shake, fast graphics, fullscreen, leave. The game goes on
## behind it. One per machine, made by Main, which does the leaving; PlayerInput opens
## and closes it.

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
	_add_view(column, unit)
	_add_button(column, "Resume", unit, _resume)
	_add_button(column, "Leave", unit, leave_pressed.emit)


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


func _fps_text() -> String:
	return "∞" if Settings.fps_limit >= Settings.NO_FPS_LIMIT else str(Settings.fps_limit)


# Side by side, so a host with many addresses still has it all on screen.
func _add_view(column: VBoxContainer, unit: float) -> void:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", roundi(GAP * unit))
	column.add_child(row)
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
	var fast := MenuKit.button(_fast_text(), unit)
	fast.pressed.connect(
		func() -> void:
			Settings.toggle_fast_graphics()
			fast.text = _fast_text().to_upper()
			vsync.text = _vsync_text().to_upper()
	)
	for button: Button in [fullscreen, vsync]:
		button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		button.custom_minimum_size.x = roundf(HALF * unit)
		row.add_child(button)
	column.add_child(shake)
	column.add_child(fast)


func _vsync_text() -> String:
	return "Vsync on" if Settings.vsync else "Vsync off"


# What was picked, and that it waits for the next launch.
func _fast_text() -> String:
	var text := "Fast graphics on" if Settings.fast_graphics else "Fast graphics off"
	var waits := Settings.fast_graphics != (Graphics.level == Graphics.Level.FAST)
	return text + (" · restart" if waits else "")


func _shake_text() -> String:
	return "Camera shake on" if FeelCamera.shake_on else "Camera shake off"


func _percent(value: float) -> String:
	return str(roundi(value * 100.0))


func _on_sensitivity(value: float) -> String:
	Settings.sensitivity = value
	return "%.2f" % value


func _resume() -> void:
	var shop_open := false
	for node: Node in get_tree().get_nodes_in_group("players"):
		var hud := (node as Player).player_hud
		shop_open = shop_open or (hud != null and hud.shop.is_open())
	close(shop_open)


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


func _add_button(column: VBoxContainer, text: String, unit: float, action: Callable) -> void:
	var button := MenuKit.button(text, unit)
	button.pressed.connect(action)
	column.add_child(button)
