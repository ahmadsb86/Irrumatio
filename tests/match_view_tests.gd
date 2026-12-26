class_name MatchViewTests
extends RefCounted

## What the world shows of the match (MatchView) and whose builds are tinted
## (TeamTint). Run by tests/test_runner.gd. The test player "1" is the viewer
## (team 0); player "2" is the other team.

const TESTS: Array[String] = [
	"test_flags_stand_drop_and_vanish",
	"test_carrier_is_marked_and_unmarked",
	"test_own_body_is_never_marked",
	"test_mints_are_dressed_and_redressed",
	"test_only_enemy_builds_are_tinted",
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
	t.check(view.stands[THEIRS].position.is_equal_approx(DROP), "where it was dropped")
	t.check_eq(view.stands[OWN].shown, FlagStand.Shown.HOME, "the other one doesn't move")
	state.set_flag(THEIRS, MatchState.Flag.CARRIED, 1, DROP, 0.0)
	view.refresh()
	t.check(not view.stands[THEIRS].visible, "a carried flag stands nowhere")
	return true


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


func test_only_enemy_builds_are_tinted() -> bool:
	var plain := _override_of(_piece(0, 1))
	t.check(plain == null, "a spawn floor or mint (no builder) keeps its look")
	t.check(_override_of(_piece(1, 1)) == null, "your own build keeps its look")
	t.check(_override_of(_piece(3, 2)) == null, "and a teammate's")
	var piece := _piece(2, 1)
	var tinted := _override_of(piece)
	t.check(tinted != null, "an enemy's is tinted")
	t.check(_override_of(_piece(2, 1)) == tinted, "all with one shared material")
	BuildFx.mark_damaged(piece)
	var damaged := _override_of(piece)
	t.check(damaged != tinted, "damage doesn't touch the shared material")
	t.check(damaged.albedo_color.get_luminance() < tinted.albedo_color.get_luminance() * 0.85, "and shows")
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


# A loose floor as built by `builder`, dressed for the viewer `me`.
func _piece(builder: int, me: int) -> Node3D:
	var piece := (load("res://floor.tscn") as PackedScene).instantiate() as Node3D
	t.root.add_child(piece)
	piece.position = Vector3(0, 50, 0)
	TeamTint.dress(piece, builder, me)
	return piece


func _override_of(piece: Node3D) -> StandardMaterial3D:
	return (piece.get_node(Floor.MESH_PATH) as MeshInstance3D).material_override as StandardMaterial3D
