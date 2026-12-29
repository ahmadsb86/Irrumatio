class_name PauseMenu
extends CanvasLayer

## Escape during a game: the host's addresses (a click copies one), mouse sensitivity,
## fullscreen, leave. The game goes on behind it. One per machine, made by
## Main, which does the leaving; PlayerInput opens and closes it.

signal leave_pressed

const GROUP := "pause_menu"
const WIDTH := 340.0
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
	_root = Control.new()
	_root.set_anchors_preset(Control.PRESET_FULL_RECT)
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
	var row := HBoxContainer.new()
	var name_label := MenuKit.label("Sensitivity", unit)
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(name_label)
	var number := MenuKit.label("%.2f" % Settings.sensitivity, unit, HudStyle.TEXT)
	row.add_child(number)
	column.add_child(row)
	var slider := MenuKit.slider(Settings.MIN_SENSITIVITY, Settings.MAX_SENSITIVITY, Settings.sensitivity, unit)
	slider.value_changed.connect(_on_sensitivity.bind(number))
	column.add_child(slider)
	_add_button(column, "Fullscreen", unit, func() -> void: Settings.toggle_fullscreen(get_window()))
	_add_button(column, "Resume", unit, _resume)
	_add_button(column, "Leave", unit, leave_pressed.emit)


func _on_sensitivity(value: float, number: Label) -> void:
	Settings.sensitivity = value
	number.text = "%.2f" % value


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
	button.text = "Copied"
	await get_tree().create_timer(COPIED_TIME).timeout
	if is_instance_valid(button):
		button.text = address


func _add_button(column: VBoxContainer, text: String, unit: float, action: Callable) -> void:
	var button := MenuKit.button(text, unit)
	button.pressed.connect(action)
	column.add_child(button)
