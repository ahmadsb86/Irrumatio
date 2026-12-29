class_name WallView
extends Node3D

## The arena's walls (WallLayout) as things to see, and for swings, throws and the build
## ray to stop at. Players are stopped by GridBody. A child of BuildWorld on every peer;
## never sends RPCs.

const CLAY: StandardMaterial3D = preload("res://models/clay_tile.tres")
const BROWN := Color(0.38, 0.26, 0.17)
## The layer built pieces are on.
const WORLD_LAYER := 8
## Gap (metres) between two walls of a streak, so each can be made out.
const SEAM := 0.03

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
	var way := WallLayout.along(box)
	var count := roundi(box.size.dot(way))
	for i in count:
		var wall := make_wall(box.size - way * (count - 1 + SEAM))
		wall.position = way * (i - (count - 1) * 0.5)
		body.add_child(wall)
	add_child(body)


## One wall of a streak; also shown once by the loading screen.
static func make_wall(size: Vector3) -> MeshInstance3D:
	if _material == null:
		_material = CLAY.duplicate() as StandardMaterial3D
		_material.albedo_color = BROWN
	var mesh := BoxMesh.new()
	mesh.size = size
	var wall := MeshInstance3D.new()
	wall.mesh = mesh
	wall.material_override = _material
	return wall
