class_name HudTests
extends RefCounted

## What the HUD shows and when: its size on big screens, the score lighting up,
## the feed's rows, and what the pause menu hides. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_hud_grows_with_the_window",
	"test_score_lights_up_for_the_scorer",
	"test_feed_only_tells_news",
	"test_pause_menu_hides_the_hud",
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
