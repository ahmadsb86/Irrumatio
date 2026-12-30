class_name WallView
extends Node3D

## The arena's walls (WallLayout) as things to see, and for swings, throws and the build
## ray to stop at. Players are stopped by GridBody. A child of BuildWorld on every peer;
## never sends RPCs.

const CLAY: StandardMaterial3D = preload("res://models/clay_tile.tres")
const BROWN := Color(0.38, 0.26, 0.17)
## The layer built pieces are on.
const WORLD_LAYER := 8
## A streak is one solid block. Where it crosses the edge between two cells, a line this
## wide (metres) goes round it, its brown times LINE_SHADE, to judge distances by.
const LINE := 0.03
const LINE_SHADE := Color(0.8, 0.8, 0.8)

static var _material: StandardMaterial3D


func _init() -> void:
	name = "Walls"
	for box in WallLayout.streaks():
		_add_streak(box)


func _add_streak(box: AABB) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = WORLD_LAYER
	body.collision_mask = 0
	body.position = box.get_center()
	var shape := BoxShape3D.new()
	shape.size = box.size
	var collider := CollisionShape3D.new()
	collider.shape = shape
	body.add_child(collider)
	body.add_child(make_wall(box.size))
	add_child(body)


## A whole streak as one mesh; a small one is also shown once by the loading screen. The
## lines are vertex colours, so they need no material of their own and look the same in
## every graphics setting.
static func make_wall(size: Vector3) -> MeshInstance3D:
	if _material == null:
		_material = FastLook.copy_of(CLAY)
		_material.albedo_color = BROWN
	var wall := MeshInstance3D.new()
	wall.mesh = _block(size)
	wall.material_override = _material
	return wall


static func _block(size: Vector3) -> ArrayMesh:
	var way := WallLayout.along(AABB(Vector3.ZERO, size))
	var end := size.dot(way) * 0.5
	var up := Vector3.UP * size.y * 0.5
	var side := way.cross(Vector3.UP)
	side *= absf(size.dot(side)) * 0.5
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var from := -end
	for line in WallLayout.cell_edges(end * 2.0):
		_stretch(tool, way * from, way * (line - LINE * 0.5), up, side, Color.WHITE)
		_stretch(tool, way * (line - LINE * 0.5), way * (line + LINE * 0.5), up, side, LINE_SHADE)
		from = line + LINE * 0.5
	_stretch(tool, way * from, way * end, up, side, Color.WHITE)
	for tip: Vector3 in [way * end, way * -end]:
		_face(tool, tip, up, side * signf(tip.dot(way)), Color.WHITE)
	tool.index()
	return tool.commit()


# The four long faces between two places along a streak.
static func _stretch(tool: SurfaceTool, a: Vector3, b: Vector3, up: Vector3, side: Vector3, shade: Color) -> void:
	var middle := (a + b) * 0.5
	var half := (b - a) * 0.5
	_face(tool, middle + side, half, up, shade)
	_face(tool, middle - side, up, half, shade)
	_face(tool, middle + up, side, half, shade)
	_face(tool, middle - up, half, side, shade)


# A flat rectangle reaching `u` and `v` to each side of `middle`, seen from where u x v points.
static func _face(tool: SurfaceTool, middle: Vector3, u: Vector3, v: Vector3, shade: Color) -> void:
	tool.set_normal(u.cross(v).normalized())
	tool.set_color(shade)
	for corner: Vector3 in [-u - v, v - u, u + v, -u - v, u + v, u - v]:
		tool.add_vertex(middle + corner)
