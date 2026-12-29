class_name HandSmear
extends MeshInstance3D

## The smear a fast bat leaves in the first-person view: a solid pale crescent along the
## last moments of its tip's path, thinning to nothing. A swing lasts only a few frames,
## and this is what lets the eye follow it. It is solid because see-through paint comes
## out dark in the hand's own see-through viewport. Owning peer only.

const LAYER := 16
const LIFE := 0.07
const COLOR := Color(1.0, 0.9, 0.74)
## How much of the bat's length the crescent is wide where it is freshest.
const WIDEST := 0.62

var _mesh := ImmediateMesh.new()
## Oldest first: [age, near end, far end], in the view's own frame.
var _marks: Array[Array] = []


func _init() -> void:
	mesh = _mesh
	layers = LAYER
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = COLOR
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = paint


## Marks the bat's place `age` seconds ago, from `inner` to `outer`.
func mark(age: float, inner: Vector3, outer: Vector3) -> void:
	_marks.append([age, inner, outer])


func tick(delta: float) -> void:
	for one in _marks:
		one[0] = float(one[0]) + delta
	while not _marks.is_empty() and float(_marks[0][0]) > LIFE:
		_marks.pop_front()


func draw() -> void:
	_mesh.clear_surfaces()
	if _marks.size() < 2:
		return
	_mesh.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for one in _marks:
		var fresh := 1.0 - clampf(float(one[0]) / LIFE, 0.0, 1.0)
		var inner := one[1] as Vector3
		var outer := one[2] as Vector3
		_mesh.surface_add_vertex(outer)
		_mesh.surface_add_vertex(outer.lerp(inner, WIDEST * fresh))
	_mesh.surface_end()
