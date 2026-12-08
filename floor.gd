class_name Floor
extends Node3D

## A buildable floor tile (1 x 0.1 x 1, top surface at the node's origin).
## Spawn floors are tinted mint (visual only, every peer).

## Mint, a touch lighter than the HUD accent so the grid lines still show.
const SPAWN_TINT := Color(0.55, 0.95, 0.8)
const SPAWN_TEXTURE: Texture2D = preload("res://addons/kenney_prototype_textures/light/texture_01.png")
const MESH_PATH := "CSGBakedMeshInstance3D"


## Recolours this floor as a spawn floor.
func mark_spawn() -> void:
	var mesh := get_node(MESH_PATH) as MeshInstance3D
	var mat := (mesh.get_active_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
	mat.albedo_texture = SPAWN_TEXTURE
	mat.albedo_color = SPAWN_TINT
	mesh.material_override = mat
