class_name SameAnswerTests
extends RefCounted

## What was made faster must still say what the plain way says: the swing's target against
## casting every ray, the mints against asking anew, the minimap against reading every
## piece. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_target_is_what_every_ray_finds",
	"test_mints_settle_as_if_asked_anew",
	"test_minimap_tiles_match_the_registry",
]
const Y := float(SeedLayout.LINE_Y)
const EYE_LEVEL := -0.6

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func _player(id: String) -> Player:
	var player := t.PLAYER_SCENE.instantiate() as Player
	player.name = id
	t.root.add_child(player)
	player.set_physics_process(false)
	return player


func test_target_is_what_every_ray_finds() -> bool:
	var dice := RandomNumberGenerator.new()
	dice.seed = 5
	# "2" swings: "1" and "3" would be an opponent and a teammate, so "1" swings at two too.
	var two := _player("2")
	var three := _player("3")
	t.player.set_physics_process(false)
	var differ := 0
	var hits := 0
	for round_number in 400:
		var alone := round_number % 3 == 0
		for player: Player in [t.player, two, three]:
			var reach := 0.0 if player == t.player else 1.9
			var off := Vector3(
				dice.randf_range(-reach, reach), dice.randf_range(-0.6, 0.6), dice.randf_range(-reach, reach)
			)
			player.global_position = Vector3(0, EYE_LEVEL, 0) + off
			player.rotation.y = dice.randf_range(-PI, PI)
			player.camera.rotation.x = dice.randf_range(-1.2, 1.2)
		if alone:
			three.global_position = Vector3(0, EYE_LEVEL, 30)
		if round_number % 2:
			var to := two.global_position - t.player.global_position
			t.player.rotation.y = atan2(-to.x, -to.z) + dice.randf_range(-0.6, 0.6)
			t.player.camera.rotation.x = dice.randf_range(-0.5, 0.5)
		await t.physics_frame
		for swinging: Player in [t.player, two]:
			var plain := _cast_every_ray(swinging)
			hits += int(plain != null)
			differ += int(MeleeHitArea.find_target(swinging) != plain)
	t.check(hits > 100, "enough swings hit something (%d)" % hits)
	t.check_eq(differ, 0, "every swing finds the same target")
	two.free()
	three.free()
	return true


# How find_target did it at first: 77 rays, the nearest opponent any of them touches.
func _cast_every_ray(attacker: Player) -> Player:
	var camera := attacker.camera
	var space := attacker.get_world_3d().direct_space_state
	var best: Player = null
	var best_dist := INF
	for point in MeleeHitArea.ray_points(MeleeHitArea.screen_box(camera.get_viewport().get_visible_rect().size)):
		var from := camera.project_ray_origin(point)
		var to := from + camera.project_ray_normal(point) * MeleeHitArea.RANGE
		var past: Array[RID] = [attacker.get_rid()]
		var hit: Dictionary = {}
		for i in MeleeHitArea.MAX_TEAMMATES_SKIPPED + 1:
			var query := PhysicsRayQueryParameters3D.create(from, to, MeleeHitArea.RAY_MASK, past)
			query.hit_from_inside = true
			hit = space.intersect_ray(query)
			var touched := hit.get("collider") as Player
			if touched == null or not MeleeHitArea.is_teammate(attacker, touched):
				break
			past.append(touched.get_rid())
			hit = {}
		var other := hit.get("collider") as Player
		if other == null:
			continue
		var dist := from.distance_to(hit.position)
		if dist < best_dist and MeleeHitArea.core_visible(space, from, other, hit.position):
			best = other
			best_dist = dist
	return best


func test_mints_settle_as_if_asked_anew() -> bool:
	var dice := RandomNumberGenerator.new()
	dice.seed = 11
	var registry: Dictionary = {}
	var owners: Dictionary = {}
	var held: Dictionary = {}
	for team in MatchRules.TEAMS:
		registry[SeedLayout.team_spawn_cell(team)] = PlacementRules.FLOOR
	for cell: Vector3 in SeedLayout.mint_cells():
		registry[cell] = PlacementRules.FLOOR
		held[cell] = MatchRules.NO_TEAM
	var fixed := registry.duplicate()
	var differ := 0
	var turned := 0
	for i in 3000:
		var cell := Vector3(dice.randi_range(0, 23), Y + maxi(dice.randi_range(-4, 2), 0), dice.randi_range(-6, 6))
		if fixed.has(cell):
			continue
		# Mostly building at first, then as much breaking.
		if registry.has(cell):
			if i > 1200 or dice.randf() < 0.1:
				registry.erase(cell)
				owners.erase(cell)
		else:
			var ramp := BuildWorld.ramp_type(PlacementRules.AXES[dice.randi_range(0, 3)])
			registry[cell] = ramp if cell.y > Y and dice.randf() < 0.6 else PlacementRules.FLOOR
			owners[cell] = 1 if dice.randf() < (0.9 if cell.x < 12 else 0.1) else 2
		var now := MintNetwork.settle(registry, owners, held)
		if i % 4 == 0:
			var reached := MintNetwork.reached()
			MintNetwork.forget()
			differ += int(MintNetwork.settle(registry, owners, held) != now or MintNetwork.reached() != reached)
		turned += int(now != held)
		held = now
	t.check(turned > 5, "mints changed hands (%d times)" % turned)
	t.check_eq(differ, 0, "the same mints and the same connected builds")
	MintNetwork.forget()
	return true


func test_minimap_tiles_match_the_registry() -> bool:
	var dice := RandomNumberGenerator.new()
	dice.seed = 3
	var map := t.player.player_hud.minimap
	var world := BuildWorld.of(t)
	var differ := 0
	for i in 400:
		var cell := Vector3(dice.randi_range(0, 9), Y + dice.randi_range(0, 3), dice.randi_range(-9, 9))
		if world.has_piece(cell):
			world.remove_piece(cell)
			if dice.randf() < 0.3:
				world.add_piece(cell, BuildWorld.ramp_type(Vector3.LEFT), 1)
		else:
			world.add_piece(cell, PlacementRules.FLOOR if dice.randf() < 0.6 else BuildWorld.ramp_type(Vector3.BACK), 1)
		if i % 3:
			continue
		map.update(t.player, 0.01)
		differ += int(_listed(map.tiles) != _listed(MinimapTiles.from_registry(world.registry)))
	t.check_eq(differ, 0, "the same tiles as reading every piece")
	return true


func _listed(tiles: Array[MinimapTiles.Tile]) -> Array[String]:
	var out: Array[String] = []
	for tile in tiles:
		out.append("%s %d" % [tile.rect, tile.level])
	out.sort()
	return out
