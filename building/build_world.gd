class_name BuildWorld
extends Node3D

## Every built piece on this machine, plus the one building registry they share.
## Runs on every peer; it never sends or receives RPCs. player.gd's RPCs call
## add_piece / remove_piece so all peers apply the same changes.
##
## Each piece node is named after its grid cell ("piece_x_y_z") and lives under
## /root/BuildWorld, so a piece has the same node path on every peer. The seed
## arena is built locally from SeedLayout on every peer; a joining client then
## replaces it with the server's snapshot (apply_snapshot).
##
## Registry: grid cell (Vector3, whole numbers) -> "floor" or "ramp:x,y,z".
## Built and broken pieces animate (BuildFx, visual only).

const NODE_NAME := "BuildWorld"
const CELL_META := "cell"
## Most pieces each player may have standing at once; breaking one gives its slot back.
## The server enforces it in the build requests.
const BUILD_QUOTA := 30
## The quota in force (tests raise it to build on a crowded fixture arena).
static var build_quota := BUILD_QUOTA

var registry: Dictionary = {}
## cell -> peer id of the player who built it (pieces from the starting line or
## a join snapshot have no owner, so they use nobody's quota).
var owners: Dictionary = {}
## peer id -> build slots left (see quota_left).
var balances: Dictionary = {}
## True while apply_snapshot runs, so loading the arena doesn't animate.
var _quiet := false

var _floor_scene: PackedScene = preload("res://floor.tscn")
var _ramp_scene: PackedScene = preload("res://Ramp.tscn")


## This machine's BuildWorld, created (with the seed arena) on first use.
static func of(tree: SceneTree) -> BuildWorld:
	var world := tree.root.get_node_or_null(NODE_NAME) as BuildWorld
	if world == null or world.is_queued_for_deletion():
		if world:
			world.name = NODE_NAME + "_old"  # free the name for the new world
		world = BuildWorld.new()
		world.name = NODE_NAME
		tree.root.add_child(world)
		world.apply_snapshot(SeedLayout.pieces())
	return world


static func cell_of(pos: Vector3) -> Vector3:
	return pos.round()


## The grid cell of a piece node, or null if `node` is not a piece.
static func piece_cell(node: Node) -> Variant:
	return node.get_meta(CELL_META) if node and node.has_meta(CELL_META) else null


## Build slots a player has left. Everyone starts with build_quota; building
## costs one, and breaking any player-built piece (yours or an opponent's)
## gives the breaker one, so breaking opponents' builds can take you above it.
func quota_left(peer_id: int) -> int:
	return balances.get(peer_id, build_quota)


## A piece in `cell` is about to be broken by `breaker`: they get its slot.
func credit_break(cell: Vector3, breaker: int) -> void:
	if owners.has(cell_of(cell)):
		balances[breaker] = quota_left(breaker) + 1


func has_piece(cell: Vector3) -> bool:
	return registry.has(cell_of(cell))


func piece_at(cell: Vector3) -> Node3D:
	return get_node_or_null(_piece_name(cell_of(cell))) as Node3D


## Adds the piece unless its cell is taken. Returns true when it was added.
func add_piece(cell: Vector3, type: String, builder := 0) -> bool:
	cell = cell_of(cell)
	if registry.has(cell):
		return false
	var data := type.split(":")
	var node: Node3D
	if data[0] == PlacementRules.FLOOR:
		node = _floor_scene.instantiate() as Node3D
		if SeedLayout.is_spawn_cell(cell):
			(node as Floor).mark_spawn()
	elif data[0] == PlacementRules.RAMP and data.size() > 1:
		node = _ramp_scene.instantiate() as Node3D
		node.rotation.y = PlacementRules.ramp_yaw(PlacementRules.parse_dir(data[1]))
	else:
		push_warning("BuildWorld: unknown piece type '%s'" % type)
		return false
	node.name = _piece_name(cell)
	node.set_meta(CELL_META, cell)
	node.position = cell
	node.add_to_group("buildable")
	add_child(node)
	registry[cell] = type
	if builder > 0:
		owners[cell] = builder
		balances[builder] = quota_left(builder) - 1
	if not _quiet:
		BuildFx.pop_in(node)
	return true


## Removes the piece in `cell`. Returns true when there was one.
func remove_piece(cell: Vector3) -> bool:
	cell = cell_of(cell)
	if not registry.has(cell):
		return false
	registry.erase(cell)
	owners.erase(cell)
	var node := piece_at(cell)
	if node:
		if not _quiet:
			BuildFx.break_up(node)
		remove_child(node)  # right away, so the name is free if the cell is rebuilt this frame
		node.queue_free()
	return true


## Makes this machine's pieces exactly `pieces` (cell -> type).
func apply_snapshot(pieces: Dictionary) -> void:
	_quiet = true
	for cell: Vector3 in registry.keys():
		remove_piece(cell)
	for cell: Vector3 in pieces:
		add_piece(cell, pieces[cell])
	_quiet = false


## Prints the registry in SeedLayout format (press P in game), to update the seed arena.
func print_layout() -> void:
	print("--- COPY START ---")
	for cell: Vector3 in registry:
		print('Vector3(%d, %d, %d): "%s",' % [cell.x, cell.y, cell.z, registry[cell]])
	print("--- COPY END ---")


static func ramp_type(dir: Vector3) -> String:
	return "%s:%d,%d,%d" % [PlacementRules.RAMP, dir.x, dir.y, dir.z]


func _piece_name(cell: Vector3) -> String:
	return "piece_%d_%d_%d" % [cell.x, cell.y, cell.z]
