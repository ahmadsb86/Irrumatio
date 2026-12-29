class_name Floor
extends Node3D

## A buildable floor tile (1 x 0.1 x 1, top surface at the node's origin).
## Spawn floors wear a mint and teal model of the same shape (visual only, every peer).

const SPAWN_MESH: ArrayMesh = preload("res://models/spawn_floor.obj")
const MESH_PATH := "CSGBakedMeshInstance3D"


## Makes this floor look like a spawn floor.
func mark_spawn() -> void:
	(get_node(MESH_PATH) as MeshInstance3D).mesh = SPAWN_MESH
