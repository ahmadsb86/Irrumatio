class_name BuildSyncTests
extends RefCounted

## Tests for the shared build world and the server's build checks: pieces
## named by grid cell, deletion by cell, snapshots for joining clients, and
## requests sent through another player's node. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_server_rejects_taken_or_unsupported_cell",
	"test_server_ignores_requests_through_other_players",
	"test_deletion_by_cell",
	"test_pieces_named_by_cell",
	"test_snapshot_replaces_world",
]

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_server_rejects_taken_or_unsupported_cell() -> bool:
	var before := t.player.building_registry.size()
	t.player.request_floor.rpc_id(1, Vector3(0, -1, 1))  # already a fixture floor
	t.player.request_floor.rpc_id(1, Vector3(2, -1, 2))  # in reach, but touches nothing
	t.player.request_ramp.rpc_id(1, Vector3(0, 0, 1), Vector3(1, 1, 0))  # not a grid direction
	t.check_eq(t.player.building_registry.size(), before, "bad build requests ignored")
	return true


func test_server_ignores_requests_through_other_players() -> bool:
	# A second player node that peer 1 does not own: requests sent through it are refused.
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	other.global_position = t.player.global_position
	var target := Vector3(0, -1, 2)
	other.request_floor.rpc_id(1, target)
	t.check(not t.player.is_buildable_at_location(target), "build through another player's node refused")
	other.request_deletion.rpc_id(1, Vector3(0, -1, 1))
	t.check(t.player.is_buildable_at_location(Vector3(0, -1, 1)), "deletion through another player's node refused")
	other.queue_free()
	return true


func test_deletion_by_cell() -> bool:
	var cell := Vector3(0, -1, 1)
	t.player.request_deletion.rpc_id(1, cell)
	t.check(not t.player.is_buildable_at_location(cell), "piece removed from the registry")
	t.check(BuildWorld.of(t).piece_at(cell) == null, "piece node removed")
	t.player.request_floor.rpc_id(1, cell)  # same cell again, same frame
	t.check(BuildWorld.of(t).piece_at(cell) != null, "cell can be rebuilt right away")
	return true


func test_pieces_named_by_cell() -> bool:
	var piece := t.root.get_node_or_null("BuildWorld/piece_0_-1_1") as Node3D
	t.check(piece is Floor, "seed piece has a cell-based path")
	if piece:
		t.check_eq(BuildWorld.piece_cell(piece), Vector3(0, -1, 1), "piece knows its cell")
	return true


func test_snapshot_replaces_world() -> bool:
	var snap := {Vector3(0, -1, 0): "floor", Vector3(5, 0, 5): "ramp:1,0,0"}
	BuildWorld.of(t).apply_snapshot(snap)
	t.check_eq(t.player.building_registry.size(), 2, "registry is exactly the snapshot")
	var pieces := t.get_nodes_in_group("buildable").filter(func(n: Node) -> bool: return n is Floor or n is Ramp)
	t.check_eq(pieces.size(), 2, "one node per snapshot piece")
	t.check(BuildWorld.of(t).piece_at(Vector3(5, 0, 5)) is Ramp, "snapshot ramp spawned")
	return true
