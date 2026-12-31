class_name MatchViewTests
extends RefCounted

## What the world shows of the match (MatchView) and that
## both teams' builds look alike. Run by tests/test_runner.gd. The test player "1" is the viewer
## (team 0); player "2" is the other team.

const TESTS: Array[String] = [
	"test_flags_stand_drop_and_vanish",
	"test_carrier_is_marked_and_unmarked",
	"test_own_body_is_never_marked",
	"test_mints_are_dressed_and_redressed",
	"test_both_teams_build_the_same_purple",
]

const OWN := 0
const THEIRS := 1
const DROP := Vector3(5, -1, 0)

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_flags_stand_drop_and_vanish() -> bool:
	var state := MatchState.of(t)
	var view := MatchView.of(t)
	for team in MatchRules.TEAMS:
		t.check_eq(view.stands[team].shown, FlagStand.Shown.HOME, "flag %d starts at home" % team)
		t.check(view.stands[team].position.is_equal_approx(MatchRules.flag_home(team)), "on its own spawn floor")
	state.set_flag(THEIRS, MatchState.Flag.DROPPED, 0, DROP, MatchRules.FLAG_RETURN_TIME)
	view.refresh()
	t.check_eq(view.stands[THEIRS].shown, FlagStand.Shown.DROPPED, "a dropped flag lies in the world")
	t.check_eq(_shown_in_row(view, THEIRS), 0, "and is gone from the rest of its row")
	t.check_eq(_shown_in_row(view, OWN), SeedLayout.FLAG_FLOORS - 1, "the one at home stands on all its floors")
	t.check(view.stands[THEIRS].position.is_equal_approx(DROP), "where it was dropped")
	t.check_eq(view.stands[OWN].shown, FlagStand.Shown.HOME, "the other one doesn't move")
	state.set_flag(THEIRS, MatchState.Flag.CARRIED, 1, DROP, 0.0)
	view.refresh()
	t.check(not view.stands[THEIRS].visible, "a carried flag stands nowhere")
	return true


func _shown_in_row(view: MatchView, team: int) -> int:
	var out := 0
	for stand: FlagStand in view.row_stands[team]:
		out += int(stand.visible)
	return out


func test_carrier_is_marked_and_unmarked() -> bool:
	var other := _add_other()
	var state := MatchState.of(t)
	var view := MatchView.of(t)
	state.set_flag(OWN, MatchState.Flag.CARRIED, 2, DROP, 0.0)
	view.refresh()
	t.check(_overlays(other) > 0, "the enemy with our flag is marked")
	t.check(view.markers[OWN].visible, "and has the icon")
	t.check_eq(_overlays(t.player), 0, "nobody else is")
	other.body_mesh.visible = false
	await t.process_frame  # comes before that frame's _process, so wait for two
	await t.process_frame
	t.check(not view.markers[OWN].visible, "no icon while its body is hidden")
	other.body_mesh.visible = true
	state.set_flag(OWN, MatchState.Flag.DROPPED, 0, DROP, 1.0)
	view.refresh()
	t.check_eq(_overlays(other), 0, "letting go takes the mark off")
	t.check(not view.markers[OWN].visible, "and the icon")
	state.set_flag(OWN, MatchState.Flag.CARRIED, 2, DROP, 0.0)
	view.refresh()
	other.queue_free()
	await t.process_frame
	await t.process_frame
	t.check(not view.markers[OWN].visible, "a carrier who leaves the game takes the icon along")
	return true


func test_own_body_is_never_marked() -> bool:
	var view := MatchView.of(t)
	MatchState.of(t).set_flag(THEIRS, MatchState.Flag.CARRIED, 1, DROP, 0.0)
	view.refresh()
	t.check_eq(_overlays(t.player), 0, "your own body stays clean")
	t.check(not view.markers[THEIRS].visible, "no icon in your face")
	return true


func test_mints_are_dressed_and_redressed() -> bool:
	var cells := SeedLayout.mint_cells()
	var world := BuildWorld.of(t)
	var state := MatchState.of(t)
	var view := MatchView.of(t)
	world.apply_snapshot(SeedLayout.pieces())
	view.refresh()
	t.check_eq(view.mint_fx.size(), cells.size(), "every mint is dressed")
	var cell := cells[0]
	t.check_eq(_owned(view, cell), 0.0, "a free mint is plain orange")
	state.set_mint(cell, THEIRS)
	t.check_eq(_owned(view, cell), 1.0, "a held one has a border")
	t.check_eq(_param(view, cell, "owner_color"), HudStyle.DANGER, "in the other team's colour")
	state.set_mint(cell, OWN)
	t.check_eq(_param(view, cell, "owner_color"), HudStyle.ACCENT, "and in ours once we take it")
	var before := world.piece_at(cell)
	world.apply_snapshot(SeedLayout.pieces())
	view.refresh()
	var after := world.piece_at(cell)
	t.check(after != before, "a snapshot rebuilds the piece")
	t.check_eq((view.mint_fx[cell] as Node).get_parent(), after, "the new piece is dressed")
	t.check_eq(_owned(view, cell), 1.0, "and still shows who holds it")
	return true


func test_both_teams_build_the_same_purple() -> bool:
	var world := BuildWorld.of(t)
	var cells: Array[Vector3] = [Vector3(10, 1, 20), Vector3(12, 1, 20)]
	for kind: String in [PlacementRules.FLOOR, BuildWorld.ramp_type(Vector3.RIGHT)]:
		for i in cells.size():
			t.check(world.add_piece(cells[i], kind, i + 1), "player %d builds a %s" % [i + 1, kind])
			t.check_eq(world.owners.get(cells[i]), i + 1, "whose it is is still known")
		var shared := _material_at(cells[0])
		t.check(shared != null and _material_at(cells[1]) == shared, "both teams' look the same")
		var plain := shared.albedo_color
		for cell in cells:
			world.mark_damaged(cell)
			t.check(_material_at(cell).albedo_color != plain, "damage shows")
		t.check_eq(shared.albedo_color, plain, "and leaves the shared material alone")
		for cell in cells:
			world.remove_piece(cell)
	return true


func _add_other() -> Player:
	var other := TestRunner.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	return other


func _overlays(player: Player) -> int:
	var n := 0
	for mesh: Node in player.body_mesh.find_children("*", "MeshInstance3D", true, false):
		if (mesh as MeshInstance3D).material_overlay and not mesh.get_parent() is FlagModel:
			n += 1
	return n


func _param(view: MatchView, cell: Vector3, param: String) -> Variant:
	var skin := (view.mint_fx[cell] as Node).get_child(0) as MeshInstance3D
	return (skin.material_override as ShaderMaterial).get_shader_parameter(param)


func _owned(view: MatchView, cell: Vector3) -> float:
	return _param(view, cell, "owned")


func _material_at(cell: Vector3) -> StandardMaterial3D:
	var piece := BuildWorld.of(t).piece_at(cell)
	return (piece.get_node(Floor.MESH_PATH) as MeshInstance3D).get_active_material(0) as StandardMaterial3D
