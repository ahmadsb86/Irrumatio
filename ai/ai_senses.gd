class_name AiSenses
extends RefCounted

## What the AI knows each decision, as one flat list of numbers for AiBrain.
## Runs on the AI's own peer only and never sends RPCs.
##
## Everything is seen from the AI's own side: "side" coordinates turn the
## arena half a circle for the non-host player, so +x always runs from its own
## spawn toward the floor it must reach. One brain can then play either end.
##
## It sees every built piece (a detailed grid around itself plus a count per
## line column for the whole arena), but the opponent only while a straight
## line from eye to eye misses every build. When the opponent is hidden it
## keeps the last place it saw them, and how long ago.

## Grid around the AI's own cell, in side coordinates (x toward the goal).
const GRID_X_MIN := -2
const GRID_X_MAX := 5
const GRID_Y_MIN := -2
const GRID_Y_MAX := 1
const GRID_Z_MIN := -2
const GRID_Z_MAX := 2
const GRID_SIZE := (GRID_X_MAX - GRID_X_MIN + 1) * (GRID_Y_MAX - GRID_Y_MIN + 1) * (GRID_Z_MAX - GRID_Z_MIN + 1)
const SELF_SIZE := 16
const OPPONENT_SIZE := 9
const COLUMN_SIZE := SeedLayout.LINE_LENGTH * 2
## Must match INPUTS in training/genome.py.
const INPUT_SIZE := SELF_SIZE + OPPONENT_SIZE + GRID_SIZE + COLUMN_SIZE
## Grid values: a floor, a ramp rising toward the goal, any other ramp.
const FLOOR_VALUE := 1.0
const RAMP_UP_VALUE := 0.66
const RAMP_OTHER_VALUE := 0.33
## Line of sight is blocked by builds only (collision layer of buildables).
const SIGHT_MASK := 8
## Scales that bring each input to roughly -1..1.
const POSITION_SCALE := 5.0
const SPEED_SCALE := 10.0
const DISTANCE_SCALE := 20.0
const MEMORY_SECONDS := 5.0
const PIECES_PER_COLUMN := 4.0
const INPUT_LIMIT := 3.0

var _host_side := true
## Where the opponent's eyes were last seen (world), and seconds since.
var _last_seen := Vector3.ZERO
var _seen_age := MEMORY_SECONDS
var _last_health := 100.0
var _ever_seen := false


func _init(host_side: bool) -> void:
	_host_side = host_side


## World <-> side coordinates (the same half turn both ways).
func to_side(pos: Vector3) -> Vector3:
	if _host_side:
		return pos
	return Vector3(SeedLayout.LINE_LENGTH - 1 - pos.x, pos.y, -pos.z)


func dir_to_side(v: Vector3) -> Vector3:
	return v if _host_side else Vector3(-v.x, v.y, -v.z)


## True while nothing built stands between the two players' eyes.
static func can_see(me: Player, opponent: Player) -> bool:
	var query := PhysicsRayQueryParameters3D.create(
		me.camera.global_position, opponent.camera.global_position, SIGHT_MASK
	)
	return me.get_world_3d().direct_space_state.intersect_ray(query).is_empty()


## The inputs for this decision. `delta` is the time since the last one.
func observe(me: Player, opponent: Player, delta: float) -> PackedFloat32Array:
	var x := PackedFloat32Array()
	x.resize(INPUT_SIZE)
	var at := _write_self(x, 0, me)
	at = _write_opponent(x, at, me, opponent, delta)
	var world := BuildWorld.of(me.get_tree())
	at = _write_grid(x, at, me, world)
	at = _write_columns(x, at, world)
	for i in x.size():
		x[i] = clampf(x[i], -INPUT_LIMIT, INPUT_LIMIT)
	return x


func _write_self(x: PackedFloat32Array, at: int, me: Player) -> int:
	var pos := to_side(me.global_position)
	var vel := dir_to_side(me.velocity)
	var facing := dir_to_side(-me.global_basis.z)
	var world := BuildWorld.of(me.get_tree())
	var values: Array[float] = [
		pos.x / float(SeedLayout.LINE_LENGTH - 1),
		(pos.y - SeedLayout.LINE_Y) / POSITION_SCALE,
		pos.z / POSITION_SCALE,
		vel.x / SPEED_SCALE,
		vel.y / SPEED_SCALE,
		vel.z / SPEED_SCALE,
		facing.x,
		facing.z,
		me.camera.rotation.x,
		1.0 if me.is_on_floor() else 0.0,
		1.0 if me.has_bat else 0.0,
		1.0 if me.held_items.equipped == HeldItems.BUILD else 0.0,
		me.health.current / PlayerHealth.MAX_HEALTH,
		world.quota_left(str(me.name).to_int()) / float(BuildWorld.BUILD_QUOTA),
		1.0 if me.player_input.is_charging() else 0.0,
		1.0 if me.movement.knocked_back else 0.0,
	]
	for v: float in values:
		x[at] = v
		at += 1
	return at


func _write_opponent(x: PackedFloat32Array, at: int, me: Player, opponent: Player, delta: float) -> int:
	_seen_age = minf(_seen_age + delta, MEMORY_SECONDS)
	var visible := opponent != null and can_see(me, opponent)
	var opp_vel := Vector3.ZERO
	if visible:
		_last_seen = opponent.camera.global_position
		_last_health = opponent.health.current
		_seen_age = 0.0
		_ever_seen = true
		opp_vel = opponent.sync_velocity
	var forward := -me.global_basis.z
	var right := me.global_basis.x
	var rel := _last_seen - me.camera.global_position if _ever_seen else Vector3.ZERO
	var values: Array[float] = [
		1.0 if visible else 0.0,
		_seen_age / MEMORY_SECONDS,
		rel.dot(forward) / DISTANCE_SCALE,
		rel.dot(right) / DISTANCE_SCALE,
		rel.y / POSITION_SCALE,
		rel.length() / DISTANCE_SCALE,
		_last_health / PlayerHealth.MAX_HEALTH,
		opp_vel.dot(forward) / SPEED_SCALE,
		opp_vel.dot(right) / SPEED_SCALE,
	]
	for v: float in values:
		x[at] = v
		at += 1
	return at


func _write_grid(x: PackedFloat32Array, at: int, me: Player, world: BuildWorld) -> int:
	var centre := to_side(BuildWorld.cell_of(me.global_position))
	for dx in range(GRID_X_MIN, GRID_X_MAX + 1):
		for dy in range(GRID_Y_MIN, GRID_Y_MAX + 1):
			for dz in range(GRID_Z_MIN, GRID_Z_MAX + 1):
				var cell := to_side(centre + Vector3(dx, dy, dz))  # back to world
				x[at] = _piece_value(world, cell)
				at += 1
	return at


func _piece_value(world: BuildWorld, cell: Vector3) -> float:
	var kind: String = world.registry.get(cell, "")
	if kind.is_empty():
		return 0.0
	if not kind.begins_with(PlacementRules.RAMP):
		return FLOOR_VALUE
	var parts := kind.trim_prefix(PlacementRules.RAMP + ":").split(",")
	if parts.size() != 3:
		return RAMP_OTHER_VALUE
	# The registry stores the way the ramp rises ("ramp:x,y,z" direction).
	var rise := dir_to_side(Vector3(parts[0].to_float(), parts[1].to_float(), parts[2].to_float()))
	return RAMP_UP_VALUE if rise.x > 0.5 else RAMP_OTHER_VALUE


# Per column of the line (from the AI's spawn to its goal): is the line floor
# still there, and how many other pieces stand in that column.
func _write_columns(x: PackedFloat32Array, at: int, world: BuildWorld) -> int:
	var length := SeedLayout.LINE_LENGTH
	var counts := PackedFloat32Array()
	counts.resize(length)
	for cell: Vector3 in world.registry:
		if SeedLayout.is_line_cell(cell):
			continue
		var column := clampi(roundi(to_side(cell).x), 0, length - 1)
		counts[column] += 1.0
	for i in length:
		var lane := to_side(Vector3(i, SeedLayout.LINE_Y, 0))
		x[at] = 1.0 if world.has_piece(lane) else 0.0
		x[at + 1] = minf(counts[i] / PIECES_PER_COLUMN, 1.0)
		at += 2
	return at
