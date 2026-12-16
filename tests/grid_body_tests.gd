class_name GridBodyTests
extends RefCounted

## GridBody's movement rules on hand-made registries: landing, walls, sliding,
## walking up and down ramps, ceilings, snapping. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_grid_lands_and_stands",
	"test_grid_wall_and_slide",
	"test_grid_walks_up_and_down_a_ramp",
	"test_grid_ramp_side_is_a_wall",
	"test_grid_ceiling_and_edge",
]
const DT := 1.0 / 165.0
const FEET := GridBody.FEET_BELOW_ORIGIN

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


static func _line(length: int) -> Dictionary:
	var reg := {}
	for x in length:
		reg[Vector3(x, 0, 0)] = PlacementRules.FLOOR
	return reg


static func _body(at: Vector3, vel: Vector3) -> GridBody:
	var g := GridBody.new()
	g.pos = at
	g.vel = vel
	return g


# Walks `ticks` ticks at `vel` horizontally, keeping it like held keys would.
static func _walk(g: GridBody, reg: Dictionary, vel: Vector3, ticks: int) -> void:
	for i in ticks:
		g.vel.x = vel.x
		g.vel.z = vel.z
		if not g.on_floor:
			g.vel.y -= PlayerMovement.GRAVITY * DT
		g.step(reg, DT)


func test_grid_lands_and_stands() -> bool:
	var reg := _line(3)
	var g := _body(Vector3(1, 1, 0), Vector3.ZERO)
	_walk(g, reg, Vector3.ZERO, 200)
	t.check(g.on_floor, "landed on the floor")
	t.check(is_equal_approx(g.pos.y - FEET, 0.0), "feet on the floor top (%.4f)" % (g.pos.y - FEET))
	t.check_eq(g.vel.y, 0.0, "standing still vertically")
	return true


func test_grid_wall_and_slide() -> bool:
	var reg := _line(3)
	for x in 3:
		reg[Vector3(x, 0, 1)] = PlacementRules.FLOOR
	reg[Vector3(2, 1, 0)] = BuildWorld.ramp_type(Vector3(0, 0, 1))  # its side faces us: a wall
	var g := _body(Vector3(1, FEET, 0), Vector3.ZERO)
	g.on_floor = true
	_walk(g, reg, Vector3(3, 0, 1), 30)
	t.check(g.pos.x <= 1.5 - GridBody.HALF_WIDTH + 0.001, "stopped flush at the wall (x %.4f)" % g.pos.x)
	t.check(g.pos.z > 0.1, "slid along it (z %.3f)" % g.pos.z)
	t.check_eq(g.vel.x, 0.0, "velocity into the wall is zeroed")
	t.check(g.on_floor, "still on the floor")
	return true


func test_grid_walks_up_and_down_a_ramp() -> bool:
	var reg := _line(2)
	reg[Vector3(2, 1, 0)] = BuildWorld.ramp_type(Vector3(1, 0, 0))  # rises from y 0 to 1
	reg[Vector3(3, 1, 0)] = PlacementRules.FLOOR
	var g := _body(Vector3(1, FEET, 0), Vector3.ZERO)
	g.on_floor = true
	_walk(g, reg, Vector3(PlayerMovement.SPEED, 0, 0), 120)
	t.check(g.on_floor, "on the ground at the top")
	t.check(is_equal_approx(g.pos.y - FEET, 1.0), "up on the top floor (feet %.3f)" % (g.pos.y - FEET))
	# On the slope, the move keeps its length along it: sqrt(1/2) of it across.
	g = _body(Vector3(2, FEET + 0.7, 0), Vector3.ZERO)
	g.on_floor = true
	var x0 := g.pos.x
	_walk(g, reg, Vector3(PlayerMovement.SPEED, 0, 0), 1)
	var across := (g.pos.x - x0) / DT
	t.check(absf(across - PlayerMovement.SPEED * sqrt(0.5)) < 0.01, "slope speed (%.3f)" % across)
	# Back down: stays on the slope the whole way.
	g = _body(Vector3(3, FEET + 1.0, 0), Vector3.ZERO)
	g.on_floor = true
	var grounded := true
	for i in 150:
		_walk(g, reg, Vector3(-PlayerMovement.SPEED, 0, 0), 1)
		grounded = grounded and g.on_floor
	t.check(grounded, "never left the ground walking down")
	t.check(is_equal_approx(g.pos.y - FEET, 0.0), "back on the low floor (%.3f at x %.3f)" % [g.pos.y - FEET, g.pos.x])
	return true


func test_grid_ramp_side_is_a_wall() -> bool:
	var reg := _line(3)
	reg[Vector3(1, 0, 1)] = PlacementRules.FLOOR
	reg[Vector3(1, 1, 2)] = BuildWorld.ramp_type(Vector3(1, 0, 0))  # its side faces us
	var g := _body(Vector3(1.1, FEET, 1), Vector3.ZERO)
	g.on_floor = true
	_walk(g, reg, Vector3(0, 0, PlayerMovement.SPEED), 60)
	t.check(g.pos.z <= 1.5 - GridBody.HALF_WIDTH + 0.001, "the ramp's middle blocks (z %.3f)" % g.pos.z)
	return true


func test_grid_ceiling_and_edge() -> bool:
	var reg := _line(3)
	reg[Vector3(1, 1, 0)] = PlacementRules.FLOOR
	var g := _body(Vector3(1, FEET, 0), Vector3(0, PlayerMovement.JUMP_VELOCITY, 0))
	g.step(reg, DT)
	for i in 30:
		g.vel.y -= PlayerMovement.GRAVITY * DT
		g.step(reg, DT)
	var head := g.pos.y - FEET + GridBody.HEIGHT
	t.check(head <= 1.0 - GridBody.SLAB + 0.0001, "head stops under the slab (%.3f)" % head)
	t.check(g.hit_cell == null or g.vel.y <= 0.0, "rising stopped")
	# Walking off the end of the line: falls once the footprint is past the edge.
	g = _body(Vector3(2, FEET, 0), Vector3.ZERO)
	g.on_floor = true
	_walk(g, reg, Vector3(PlayerMovement.SPEED, 0, 0), 20)
	t.check(g.on_floor, "still standing with part of the footprint on")
	_walk(g, reg, Vector3(PlayerMovement.SPEED, 0, 0), 60)
	t.check(not g.on_floor and g.pos.y < FEET, "fell off the edge")
	return true
