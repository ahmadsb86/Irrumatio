extends SceneTree

## Dev only, run by models/body.py: takes the limbs it made (a JSON file of triangles
## for each bone) and saves them as skinned meshes, every corner held by one bone.
## The rig's Skin binds bones in the order they have in the skeleton.

const RIG := "res://Assets/Characters/Dummy.glb"
const CLAY := "res://models/clay.tres"
const BODY := "res://models/player_body.res"
const ARM := "res://models/player_arm.res"
const ARM_LIMBS: Array[String] = ["upperarm.r", "lowerarm.r", "hand.r"]
## The first-person sleeve reaches as far as the hand goes: the shoulder's half of the
## upper arm hangs on a bone of its own, so only the stretch between the two gives.
const SLEEVE := "upperarm.r"
const SLEEVE_ROOT_BONE := "chest"
## Halfway from the shoulder to the elbow, in the figure's own frame (X points to its left).
const SLEEVE_MIDDLE := -0.33


func _initialize() -> void:
	var text := FileAccess.get_file_as_string(OS.get_cmdline_user_args()[0])
	var limbs := JSON.parse_string(text) as Dictionary
	var rig := (load(RIG) as PackedScene).instantiate()
	var skeleton := rig.find_children("*", "Skeleton3D", true, false)[0] as Skeleton3D
	var all: Array[String] = []
	all.assign(limbs.keys())
	_save(BODY, "player_body", limbs, all, skeleton, true)
	_save(ARM, "player_arm", limbs, ARM_LIMBS, skeleton, false)
	rig.free()
	quit()


func _save(
	path: String, title: String, limbs: Dictionary, chosen: Array[String], skeleton: Skeleton3D, both_sides: bool
) -> void:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for limb in chosen:
		var root_bone := skeleton.find_bone(SLEEVE_ROOT_BONE) if limb == SLEEVE and not both_sides else -1
		_add(tool, limbs[limb] as Dictionary, skeleton.find_bone(limb), false, root_bone)
		if both_sides and limb.ends_with(".r"):
			_add(tool, limbs[limb] as Dictionary, skeleton.find_bone(limb.trim_suffix("r") + "l"), true)
	tool.index()
	tool.set_material(load(CLAY) as Material)
	var mesh := tool.commit()
	mesh.resource_name = title
	print(path, ": ", mesh.surface_get_array_index_len(0) / 3.0, " triangles, ", mesh.get_aabb())
	ResourceSaver.save(mesh, path, ResourceSaver.FLAG_COMPRESS)


# Adds a limb. The engine winds triangles the other way round than OpenSCAD, and a
# mirrored limb (the left side) turns them once more. With a `root_bone`, corners on the
# body's side of SLEEVE_MIDDLE hang on that instead.
func _add(tool: SurfaceTool, limb: Dictionary, bone: int, mirrored: bool, root_bone := -1) -> void:
	var points := limb["points"] as Array
	var normals := limb["normals"] as Array
	var colours := limb["colours"] as Array
	var side := Vector3(-1.0 if mirrored else 1.0, 1.0, 1.0)
	for i in range(points.size() / 3):
		var at := i * 3
		if not mirrored:
			at = (i - i % 3 + 2 - i % 3) * 3
		var at_root := root_bone >= 0 and float(points[at]) > SLEEVE_MIDDLE
		tool.set_bones(PackedInt32Array([root_bone if at_root else bone, 0, 0, 0]))
		tool.set_weights(PackedFloat32Array([1.0, 0.0, 0.0, 0.0]))
		tool.set_color(Color(colours[at] as float, colours[at + 1] as float, colours[at + 2] as float))
		tool.set_normal(_vector(normals, at) * side)
		tool.add_vertex(_vector(points, at) * side)


func _vector(from: Array, at: int) -> Vector3:
	return Vector3(from[at] as float, from[at + 1] as float, from[at + 2] as float)
