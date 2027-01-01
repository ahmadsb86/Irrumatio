class_name MinimapTests
extends RefCounted

## The minimap: which tiles it draws for the builds (MinimapTiles), and the
## panel itself (Minimap: its view, whose side is below, the links). Run by
## tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_minimap_levels",
	"test_minimap_shows_topmost_piece",
	"test_minimap_ramp_is_two_halves",
	"test_minimap_bounds",
	"test_minimap_tower_has_four_levels",
	"test_minimap_follows_builds_and_links",
	"test_minimap_own_spawn_is_at_the_bottom",
	"test_minimap_shades_are_even_steps",
	"test_minimap_zoom_follows_you",
	"test_map_and_graphics_settings",
	"test_old_map_size_default_moves_on",
]
const GROUND := float(SeedLayout.LINE_Y)

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_minimap_levels() -> bool:
	for step in MinimapTiles.LEVELS:
		t.check_eq(MinimapTiles.level_of(GROUND + step), step, "%d m up is level %d" % [step, step])
	var top := GROUND + PlacementRules.BUILD_LEVELS
	t.check_eq(MinimapTiles.level_of(top), MinimapTiles.LEVELS - 1, "the highest floor shares the last level")
	t.check_eq(MinimapTiles.level_of(GROUND - 3.0), 0, "nothing is below the first level")
	return true


func test_minimap_shows_topmost_piece() -> bool:
	var tiles := (
		MinimapTiles
		. from_registry(
			{
				Vector3(3, GROUND + 2, 4): PlacementRules.FLOOR,
				Vector3(3, GROUND, 4): PlacementRules.FLOOR,
				Vector3(3, GROUND + 1, 4): BuildWorld.ramp_type(Vector3.RIGHT),
			}
		)
	)
	t.check_eq(tiles.size(), 1, "a stack is one tile")
	t.check_eq(tiles[0].level, 2, "at the height of its top piece")
	t.check_eq(tiles[0].rect, Rect2(2.5, 3.5, 1, 1), "over its cell, z down the board")
	return true


func test_minimap_ramp_is_two_halves() -> bool:
	# Where the high half of a ramp in the cell (0, 0) lies.
	var high_halves: Dictionary[Vector3, Rect2] = {
		Vector3.RIGHT: Rect2(0, -0.5, 0.5, 1),
		Vector3.LEFT: Rect2(-0.5, -0.5, 0.5, 1),
		Vector3.BACK: Rect2(-0.5, 0, 1, 0.5),
		Vector3.FORWARD: Rect2(-0.5, -0.5, 1, 0.5),
	}
	for dir in high_halves:
		var tiles := MinimapTiles.from_registry({Vector3(0, GROUND + 2, 0): BuildWorld.ramp_type(dir)})
		t.check_eq(tiles.size(), 2, "a ramp is two rectangles")
		for tile in tiles:
			var is_high := tile.rect.is_equal_approx(high_halves[dir])
			t.check_eq(tile.level, 2 if is_high else 1, "ramp %s: half %s has its end's level" % [dir, tile.rect])
		t.check(tiles[0].level != tiles[1].level, "ramp %s: one half is the high end" % dir)
		t.check(not tiles[0].rect.intersects(tiles[1].rect), "the halves don't overlap")
		t.check_eq(MinimapTiles.bounds(tiles), Rect2(-0.5, -0.5, 1, 1), "together they fill the cell")
	return true


func test_minimap_bounds() -> bool:
	t.check_eq(MinimapTiles.bounds(MinimapTiles.from_registry({})), Rect2(), "no builds, no bounds")
	var mint := SeedLayout.mint_cells()[0]
	t.check_eq(MinimapTiles.from_registry({mint: PlacementRules.FLOOR}).size(), 0, "a mint is no tile")
	var above := {mint: PlacementRules.FLOOR, mint + Vector3.UP: PlacementRules.FLOOR}
	t.check_eq(MinimapTiles.from_registry(above).size(), 1, "a floor over it is")
	var tiles := MinimapTiles.from_registry(
		{Vector3(-2, GROUND, 5): PlacementRules.FLOOR, Vector3(4, GROUND, -1): PlacementRules.FLOOR}
	)
	t.check_eq(MinimapTiles.bounds(tiles), Rect2(-2.5, -1.5, 7, 7), "bounds reach round every tile")
	return true


func test_minimap_tower_has_four_levels() -> bool:
	var registry: Dictionary = {}
	for step in PlacementRules.BUILD_LEVELS + 1:
		registry[Vector3(step, GROUND + step, 0)] = PlacementRules.FLOOR
		if step > 0:
			registry[Vector3(step, GROUND + step, 1)] = BuildWorld.ramp_type(Vector3.RIGHT)
	var seen: Dictionary[int, bool] = {}
	for tile in MinimapTiles.from_registry(registry):
		seen[tile.level] = true
	t.check_eq(seen.size(), MinimapTiles.LEVELS, "every height there is gives four shades")
	return true


func test_minimap_follows_builds_and_links() -> bool:
	var map := t.player.player_hud.minimap
	var world := BuildWorld.of(t)
	map.update(t.player, 1.0)
	var before := map.tiles.size()
	t.check(map.view.encloses(Rect2(-0.5, -6, 41, 12)), "the whole arena is in view")
	world.add_piece(Vector3(60, GROUND, 0), PlacementRules.FLOOR, 2)
	for i in 20:
		map.update(t.player, 1.0)
	t.check_eq(map.tiles.size(), before + 1, "a new floor shows, whoever built it")
	t.check(map.view.has_point(Vector2(60.5, 0)), "the view widens to a floor past the edge")
	t.check(Rect2(Vector2.ZERO, Minimap.PANEL_SIZE).has_point(map.to_panel(Vector2(60.5, 0))), "it is on the panel")
	var teleports := TeleportWorld.of(t)
	for i in 2:
		var piece := TeleportPiece.make(i + 1, TeleportPiece.ORTHO, 1)
		piece.cell = Vector3(4 + i * 5, GROUND + i, 0)
		teleports.place(piece)
	map.update(t.player, 0.0)
	t.check_eq(map.links.size(), 1, "a teleport connection shows")
	teleports.lift(Vector3(4, GROUND, 0))
	map.update(t.player, 0.0)
	t.check_eq(map.links.size(), 0, "and goes when it is broken")
	t.check_eq(map.pieces.size(), 1, "a teleporter shows without any connection")
	var cell_size := map.to_panel(Vector2.ZERO).y - map.to_panel(Vector2(1, 0)).y
	var sign_size := map.sign_rect(map.pieces[0]).size
	t.check(maxf(sign_size.x, sign_size.y) <= ceilf(cell_size), "its sign is no bigger than a tile")
	t.check(minf(sign_size.x, sign_size.y) >= cell_size - 2.0, "and about as big")
	teleports.set_all([] as Array[TeleportPiece])
	return true


func test_minimap_own_spawn_is_at_the_bottom() -> bool:
	var other := TestRunner.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	for player: Player in [t.player, other]:
		var map := Minimap.new()
		map.update(player, 0.0)
		var team := SeedLayout.team_of(str(player.name).to_int())
		var own := map.to_panel(TeleportRules.flat(SeedLayout.team_spawn_cell(team)))
		var far := map.to_panel(TeleportRules.flat(SeedLayout.team_spawn_cell(MatchRules.other_team(team))))
		t.check(own.y > far.y and is_equal_approx(own.x, far.x), "team %d sees its own spawn at the bottom" % team)
		map.free()
	other.queue_free()
	return true


func test_minimap_shades_are_even_steps() -> bool:
	var steps: Array[float] = []
	for i in Minimap.SHADES.size() - 1:
		steps.append(_lightness(Minimap.SHADES[i + 1]) - _lightness(Minimap.SHADES[i]))
	for step in steps:
		t.check(absf(step - steps[0]) < 1.0, "a step of %.1f looks like the first, %.1f" % [step, steps[0]])
	return true


# CIELAB lightness: how bright a colour looks, 0 to 100.
func _lightness(color: Color) -> float:
	return 116.0 * pow(color.srgb_to_linear().get_luminance(), 1.0 / 3.0) - 16.0


func test_minimap_zoom_follows_you() -> bool:
	var map := Minimap.new()
	var from := t.player.global_position
	t.player.global_position = Vector3(20, 0, 0)
	map.update(t.player, 0.0)
	var cell_size := map.to_panel(Vector2.ZERO).y - map.to_panel(Vector2(1, 0)).y
	Settings.map_zoom = 3.0
	map.update(t.player, 0.0)
	var zoomed := map.to_panel(Vector2.ZERO).y - map.to_panel(Vector2(1, 0)).y
	t.check(is_equal_approx(zoomed, cell_size * 3.0), "three times the zoom, three times the size")
	t.check(map.to_panel(Vector2(20, 0)).is_equal_approx(Minimap.PANEL_SIZE * 0.5), "you are in the middle")
	t.player.global_position = Vector3(-200, 0, 0)
	map.update(t.player, 0.0)
	var low := map.to_panel(map.view.position).y
	t.check(is_equal_approx(low, Minimap.PANEL_SIZE.y - Minimap.PADDING), "but it stops at the arena's edge")
	Settings.map_zoom = 1.0
	t.player.global_position = from
	map.free()
	return true


func test_map_and_graphics_settings() -> bool:
	const FILE := "user://map_settings_test.cfg"
	Settings.load_all("user://no_such_file.cfg")
	t.check_eq(Settings.look, Settings.Look.NORMAL, "a fresh install starts on normal graphics")
	t.check(Settings.vsync, "with vsync")
	t.check_eq(Settings.map_zoom, 1.0, "and the whole arena on the map")
	t.check_eq(Settings.map_size, 0.8, "which is at 80%")
	Settings.map_size = 1.1
	Settings.map_zoom = 2.5
	Settings.save(FILE)
	Settings.load_all("user://no_such_file.cfg")
	Settings.load_all(FILE)
	t.check(is_equal_approx(Settings.map_size, 1.1), "the map's size is kept")
	t.check(is_equal_approx(Settings.map_zoom, 2.5), "and its zoom")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	Settings.load_all()
	Settings.map_size = Settings.DEFAULT_MAP_SIZE
	Settings.map_zoom = 1.0
	return true


func test_old_map_size_default_moves_on() -> bool:
	const FILE := "user://old_map_size_test.cfg"
	var before := Settings.map_size
	for old: float in [1.0, 1.1]:
		var file := ConfigFile.new()
		file.set_value(Settings.SECTION, "map_size", old)
		file.save(FILE)
		Settings.load_all(FILE)
		var wanted := 0.8 if old == 1.0 else old
		t.check(is_equal_approx(Settings.map_size, wanted), "an old file's %.1f loads as %.1f" % [old, wanted])
	Settings.map_size = 1.0
	Settings.save(FILE)
	Settings.load_all(FILE)
	t.check(is_equal_approx(Settings.map_size, 1.0), "but 100% picked from now on is kept")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(FILE))
	Settings.load_all()
	Settings.map_size = before
	return true
