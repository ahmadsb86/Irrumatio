class_name Floor
extends Node3D

## A buildable floor tile (1 x 0.1 x 1, top surface at the node's origin).
## Spawn floors wear a mint and teal model of the same shape (visual only, every peer).

const SPAWN_MESH: ArrayMesh = preload("res://models/spawn_floor.obj")
const CLAY: StandardMaterial3D = preload("res://models/clay_tile.tres")
## A little light of its own: the violet shade would turn plain mint slate blue.
const SPAWN_GLOW := Color(0.05, 0.22, 0.15)
const MESH_PATH := "CSGBakedMeshInstance3D"

static var _spawn_material: StandardMaterial3D


## Makes this floor look like a spawn floor.
func mark_spawn() -> void:
	if _spawn_material == null:
		_spawn_material = CLAY.duplicate() as StandardMaterial3D
		_spawn_material.emission_enabled = true
		_spawn_material.emission = SPAWN_GLOW
	var mesh := get_node(MESH_PATH) as MeshInstance3D
	mesh.mesh = SPAWN_MESH
	mesh.material_override = _spawn_material
