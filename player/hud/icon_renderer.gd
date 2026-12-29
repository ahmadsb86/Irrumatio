class_name IconRenderer
extends RefCounted

## Renders a 3D model (the bat, a floor or ramp piece, the KayKit Dummy) once into a
## small transparent texture for HUD icons. Each icon gets its own world, so
## nothing it draws shows up in the game. Owning peer only.

const LIGHT_ANGLES := Vector3(-50.0, -35.0, 0.0)
const AMBIENT := Color(0.75, 0.78, 0.85)
const AMBIENT_ENERGY := 0.7
const LIGHT_ENERGY := 1.4
const LIGHT := Color(1.0, 0.93, 0.82)
## Margin round the framed model, as a share of its size.
const MARGIN := 1.15


## Draws `scene` into a size x size texture under `parent`, seen from yaw /
## pitch (degrees). `focus` picks the share of the model's height to frame,
## counted from the top (1 = whole model, 0.3 = just the head). `roll`
## (degrees) tilts the picture, e.g. to lay a bat across the icon.
## `zoom_out` shows more, for a tilted model whose corners would be cut off.
static func render(
	parent: Node,
	scene: PackedScene,
	size: int,
	yaw: float,
	pitch: float,
	focus: float = 1.0,
	roll: float = 0.0,
	zoom_out: float = 1.0
) -> Texture2D:
	var viewport := SubViewport.new()
	viewport.size = Vector2i(size, size)
	viewport.own_world_3d = true
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	parent.add_child(viewport)

	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = AMBIENT
	env.ambient_light_energy = AMBIENT_ENERGY
	var world_env := WorldEnvironment.new()
	world_env.environment = env
	viewport.add_child(world_env)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = LIGHT_ANGLES
	light.light_energy = LIGHT_ENERGY
	light.light_color = LIGHT
	viewport.add_child(light)

	var model := scene.instantiate() as Node3D
	_leave_groups(model)
	viewport.add_child(model)
	var box := _bounds(model)
	if focus < 1.0:
		var keep := box.size.y * focus
		box.position.y = box.end.y - keep
		box.size.y = keep

	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = maxf(box.size.length() * 0.6, 0.01) * MARGIN * zoom_out
	var dir := Basis.from_euler(Vector3(deg_to_rad(pitch), deg_to_rad(yaw), 0.0)) * Vector3.BACK
	camera.position = box.get_center() + dir * (box.size.length() * 2.0 + 1.0)
	camera.far = box.size.length() * 6.0 + 4.0
	viewport.add_child(camera)
	camera.look_at(box.get_center())
	camera.rotate_object_local(Vector3.FORWARD, deg_to_rad(roll))
	camera.current = true
	return viewport.get_texture()


## Groups are tree-wide, so an icon's copy of a piece must not show up in
## "buildable" lookups.
static func _leave_groups(root: Node) -> void:
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		for group: StringName in node.get_groups():
			node.remove_from_group(group)


## Combined bounds of every mesh under `root`, in root's space.
static func _bounds(root: Node3D) -> AABB:
	var box := AABB()
	var first := true
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		var mesh := node as MeshInstance3D
		if mesh == null:
			continue
		var mesh_box := root.global_transform.affine_inverse() * mesh.global_transform * mesh.get_aabb()
		box = mesh_box if first else box.merge(mesh_box)
		first = false
	return box
