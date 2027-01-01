class_name HudTests
extends RefCounted

## What the HUD shows and when: its size on big screens, the score lighting up,
## the feed's rows, and what the pause menu hides. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_hud_grows_with_the_window",
	"test_score_lights_up_for_the_scorer",
	"test_feed_only_tells_news",
	"test_pause_menu_hides_the_hud",
	"test_knockback_and_bhops_are_named",
	"test_stats_show_the_one_percent_low",
	"test_frame_rate_settings",
	"test_weapon_bob_setting",
	"test_pause_menu_tabs",
	"test_text_is_plain_capitals",
]

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_hud_grows_with_the_window() -> bool:
	t.check_eq(HudScale.factor_for(Vector2(1152, 648)), 1.0, "a small window keeps the HUD's own size")
	t.check_eq(HudScale.factor_for(Vector2(2560, 1440)), 1.6, "a 1440p screen enlarges it")
	var layer := t.player.player_hud.health_bar.get_parent() as HudScale
	t.check(layer != null, "the pieces sit in the scaled layer")
	var covered := layer.size * layer.scale
	t.check(covered.is_equal_approx(layer.get_viewport_rect().size), "which covers the whole window")
	return true


func test_score_lights_up_for_the_scorer() -> bool:
	var hud := t.player.player_hud.match_hud
	hud._show_score(Vector2i(0, 0))
	t.check_eq(hud._score.modulate, Color.WHITE, "quiet at the start")
	hud._show_score(Vector2i(1, 0))
	t.check_eq(hud._score.modulate, HudStyle.ACCENT, "mint when your team scores")
	hud._show_score(Vector2i(1, 1))
	t.check_eq(hud._score.modulate, HudStyle.DANGER, "red when the others do")
	hud._show_score(Vector2i(0, 0))
	t.check_eq(hud._score.modulate, Color.WHITE, "a new match is no point")
	return true


func test_feed_only_tells_news() -> bool:
	var feed := t.player.player_hud.combat_feed
	var before := feed._lines.size()
	feed.on_opponent_down(t.player, false, true)
	t.check_eq(feed._lines.size(), before, "your own knockout only gets the KO diamond")
	feed.on_opponent_down(t.player, true, false)
	t.check_eq(feed._lines.size(), before + 1, "somebody falling gets a row")
	return true


func test_pause_menu_hides_the_hud() -> bool:
	var menu := PauseMenu.new()
	t.root.add_child(menu)
	menu.open()
	t.player.player_hud.update(0.0)
	t.check(not t.player.hud.visible, "nothing of the HUD shows through the pause menu")
	menu.close(true)
	t.player.player_hud.update(0.0)
	t.check(t.player.hud.visible, "and it is back afterwards")
	menu.free()
	return true


func test_knockback_and_bhops_are_named() -> bool:
	var health := HealthBar.new()
	t.root.add_child(health)
	health.update(PlayerHealth.MAX_HEALTH, 0.0)
	t.check_eq(health._knockback.text, "Knockback ×1.2", "full health takes the least knockback")
	health.update(PlayerHealth.MAX_HEALTH * 0.2, 0.0)
	t.check_eq(health._knockback.text, "Knockback ×1.8", "and more as health drops")
	t.check_eq(HealthBar.strip_color(PlayerHealth.MAX_HEALTH), HudStyle.ACCENT, "the strip is mint at full health")
	t.check_eq(HealthBar.strip_color(HealthBar.HURT_HEALTH), HudStyle.WARN, "yellow when hurt")
	t.check_eq(HealthBar.strip_color(HealthBar.LOW_HEALTH), HudStyle.DANGER, "and red when low")
	health.free()
	var speed := Speedometer.new()
	t.root.add_child(speed)
	speed.update(0.0, 5.0, 0)
	t.check(not speed._streak.visible, "no streak, no text")
	speed.update(100.0, 10.0, 0)
	t.check_eq(speed._number.text, "22.4", "10 metres per second in miles per hour")
	t.check_eq(speed._unit.text, "mph", "and it says so")
	speed.update(0.0, 5.0, 3)
	t.check(speed._streak.visible, "a streak shows")
	t.check_eq(speed._streak.text, "Bhop ×3", "by name")
	speed.free()
	return true


func test_stats_show_the_one_percent_low() -> bool:
	var frames: PackedFloat32Array = []
	frames.resize(200)
	frames.fill(0.01)
	t.check(is_equal_approx(DebugHud.low_fps(frames), 100.0), "even frames: the low is the frame rate")
	frames[50] = 0.03
	frames[120] = 0.05
	t.check(is_equal_approx(DebugHud.low_fps(frames), 25.0), "else the average of the slowest 1%")
	t.check_eq(DebugHud.low_fps([]), 0.0, "no frames yet")
	var stats := t.player.player_hud.debug_hud
	stats._add_frame(0.02)
	stats._refresh(t)
	t.check(stats.panel.visible, "shown without pressing anything")
	t.check(stats.fps_label.text.contains("1% low"), "frame rate with its 1% low")
	t.check(stats.net_label.text.contains("player"), "and who is in")
	return true


func test_frame_rate_settings() -> bool:
	const FILE := "user://settings_test.cfg"
	var vsync := Settings.vsync
	var limit := Settings.fps_limit
	var engine_limit := Engine.max_fps
	Settings.set_fps_limit(120)
	t.check_eq(Engine.max_fps, 120, "the limit works at once")
	Settings.vsync = false
	Settings.save(FILE)
	Settings.vsync = true
	Settings.set_fps_limit(Settings.NO_FPS_LIMIT)
	t.check_eq(Engine.max_fps, 0, "the slider's end is no limit at all")
	Settings.load_all(FILE)
	t.check(not Settings.vsync, "vsync is kept in the file")
	t.check_eq(Settings.fps_limit, 120, "and so is the limit")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	Settings.load_all()
	Settings.vsync = vsync
	Settings.fps_limit = limit
	Engine.max_fps = engine_limit
	return true


func test_weapon_bob_setting() -> bool:
	const FILE := "user://test_bob.cfg"
	var before := HandSway.bob
	HandSway.bob = 0.0
	Settings.save(FILE)
	HandSway.bob = 1.0
	Settings.load_all(FILE)
	t.check_eq(HandSway.bob, 0.0, "a weapon that stays still is kept in the file")
	for old: Array in [[1.0, 0.0], [0.5, 0.5]]:
		var file := ConfigFile.new()
		file.set_value(Settings.SECTION, "weapon_bob", old[0])
		file.save(FILE)
		Settings.load_all(FILE)
		t.check_eq(HandSway.bob, old[1], "an older file's %.1f, which was the default at 1" % old[0])
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	Settings.load_all()
	HandSway.bob = before
	return true


func test_pause_menu_tabs() -> bool:
	var menu := PauseMenu.new()
	t.root.add_child(menu)
	menu.open()
	for tab: String in menu._tabs():
		menu._show_tab(tab)
		t.check_eq(menu._page.get_child_count(), 1, "%s replaces the tab before it" % tab)
		t.check(menu._page.get_child(0).get_child_count() > 0, "%s has something in it" % tab)
	menu.close(true)
	menu.free()
	return true


func test_text_is_plain_capitals() -> bool:
	var label := HudStyle.small(12)
	t.check(label.uppercase, "labels are in capitals")
	t.check(not label.has_theme_color_override("font_shadow_color"), "with no shadow")
	label.free()
	var button := MenuKit.button("Host", 1.0)
	t.check_eq(button.text, "HOST", "and so are buttons")
	button.free()
	return true
