class_name VideoTab
extends RefCounted

## The pause menu's picture settings: fullscreen, vsync, frame rate limit, graphics.
## This machine only.


static func fill(column: VBoxContainer, unit: float) -> void:
	var fps := MenuKit.slider(Settings.MIN_FPS, Settings.NO_FPS_LIMIT, Settings.fps_limit, unit)
	fps.step = Settings.FPS_STEP
	var limited := func(value: float) -> String:
		Settings.set_fps_limit(roundi(value))
		return _fps_text()
	column.add_child(MenuKit.slider_row("Max fps", fps, _fps_text(), unit, limited))
	var fullscreen := MenuKit.button("Fullscreen", unit)
	fullscreen.pressed.connect(func() -> void: Settings.toggle_fullscreen(fullscreen.get_window()))
	var vsync := MenuKit.button(_vsync_text(), unit)
	vsync.pressed.connect(
		func() -> void:
			Settings.toggle_vsync()
			vsync.text = _vsync_text().to_upper()
	)
	column.add_child(MenuKit.pair(fullscreen, vsync, unit))
	var look := MenuKit.button(_look_text(), unit)
	look.pressed.connect(
		func() -> void:
			Settings.next_look()
			look.text = _look_text().to_upper()
			vsync.text = _vsync_text().to_upper()
	)
	column.add_child(look)


static func _fps_text() -> String:
	return "∞" if Settings.fps_limit >= Settings.NO_FPS_LIMIT else str(Settings.fps_limit)


static func _vsync_text() -> String:
	return "Vsync on" if Settings.vsync else "Vsync off"


# What was picked, and that it waits for the next launch.
static func _look_text() -> String:
	var text := "Graphics %s" % (Settings.Look.find_key(Settings.look) as String).to_lower()
	return text + (" · restart" if Settings.look != Settings.look_now else "")
