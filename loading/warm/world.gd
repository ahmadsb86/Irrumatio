extends RefCounted

## What the world's own materials add to the loading screen, see WarmUp: chunks of a
## broken tile, and one of every plant and piece of the land. The land itself is drawn
## behind the loading screen, but what is out of that camera's sight or hidden by
## distance would otherwise be prepared in the middle of a match.

const LANDSCAPE: PackedScene = preload("res://scenery/landscape.tscn")
const TILE: Material = preload("res://models/clay_tile.tres")
## The land is hundreds of metres wide: each sample is shrunk to about this size.
const SAMPLE_SIZE := 0.5


static func things() -> Array[Callable]:
	var made: Array[Callable] = [_broken_tile]
	var land := LANDSCAPE.instantiate()
	for found: Node in land.find_children("*", "GeometryInstance3D", true, false):
		var sample := _sample(found as GeometryInstance3D)
		if sample:
			made.append(_same.bind(sample))
	land.free()
	return made


static func _broken_tile() -> Node3D:
	return TileDebris.make(Transform3D.IDENTITY, TILE)


static func _same(sample: Node3D) -> Node3D:
	return sample


# A MultiMesh needs a program of its own, so its sample is a MultiMesh too, of one.
static func _sample(part: GeometryInstance3D) -> Node3D:
	var size := part.get_aabb().size.length()
	var sample: GeometryInstance3D
	if part is MeshInstance3D:
		var single := MeshInstance3D.new()
		single.mesh = (part as MeshInstance3D).mesh
		sample = single
	elif part is MultiMeshInstance3D and (part as MultiMeshInstance3D).multimesh:
		var field := (part as MultiMeshInstance3D).multimesh
		var one := MultiMesh.new()
		one.transform_format = field.transform_format
		one.use_colors = field.use_colors
		one.use_custom_data = field.use_custom_data
		one.mesh = field.mesh
		one.instance_count = 1
		one.set_instance_transform(0, Transform3D.IDENTITY)
		if one.use_colors:
			one.set_instance_color(0, Color.WHITE)
		if one.use_custom_data:
			one.set_instance_custom_data(0, Color.WHITE)
		size = field.mesh.get_aabb().size.length()
		var many := MultiMeshInstance3D.new()
		many.multimesh = one
		sample = many
	else:
		return null
	sample.material_override = part.material_override
	sample.cast_shadow = part.cast_shadow
	# The loading screen only sets its place, so the size stays.
	sample.scale = Vector3.ONE * SAMPLE_SIZE / maxf(size, 0.001)
	return sample
