class_name BatSmear
extends MeshInstance3D

## The smear a fast bat leaves: a solid pale crescent along the last moments of its tip's
## path, thinning to nothing. A swing lasts only a few frames, and this is what lets the
## eye follow it. It is solid because see-through paint comes out dark in the
## first-person hand's own see-through viewport. Visual only; never sends RPCs.

const LIFE := 0.09
const COLOR := Color(1.0, 0.9, 0.74)
## How much of the bat's length the crescent is wide where it is freshest.
const WIDEST := 0.62
## The path between two marks is drawn in this many pieces, curved like its neighbours.
const PIECES := 3
## Seconds between two marks with fast graphics. At many hundred frames a second there are
## far more of them than the crescent needs, and each costs time in every frame.
const APART := 1.0 / 240.0

## The least it is thick where it is freshest (view metres, downward): a flat sweep is seen
## from its edge and would be a hair.
var thick := 0.0
var _mesh := ImmediateMesh.new()
## Oldest first: [age, near end, far end], in this node's own frame.
var _marks: Array[Array] = []


func _init(render_layer: int) -> void:
	mesh = _mesh
	layers = render_layer
	cast_shadow = SHADOW_CASTING_SETTING_OFF
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = COLOR
	paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	material_override = paint


## Marks the bat's place `age` seconds ago, from `inner` to `outer`.
func mark(age: float, inner: Vector3, outer: Vector3) -> void:
	# The newest one goes with the bat until the one before it is far enough behind.
	if FastLook.on and _marks.size() > 1 and float(_marks[-2][0]) - age < APART:
		_marks[-1] = [age, inner, outer]
	else:
		_marks.append([age, inner, outer])


func clear() -> void:
	_marks.clear()
	_mesh.clear_surfaces()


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
	for i in _marks.size() - 1:
		for piece in PIECES:
			_edge(i, float(piece) / PIECES)
	_edge(_marks.size() - 2, 1.0)
	_mesh.surface_end()


# One pair of corners, `share` of the way from mark `i` to the next.
func _edge(i: int, share: float) -> void:
	var a := _marks[i]
	var b := _marks[i + 1]
	var before := _marks[maxi(i - 1, 0)]
	var after := _marks[mini(i + 2, _marks.size() - 1)]
	var ends: Array[Vector3] = []
	for end: int in [1, 2]:
		ends.append(
			(a[end] as Vector3).cubic_interpolate(
				b[end] as Vector3, before[end] as Vector3, after[end] as Vector3, share
			)
		)
	var fresh := 1.0 - clampf(lerpf(float(a[0]), float(b[0]), share) / LIFE, 0.0, 1.0)
	# To a point at its tail, however young that is.
	fresh = minf(fresh, sqrt((i + share) / (_marks.size() - 1)))
	_mesh.surface_add_vertex(ends[1])
	_mesh.surface_add_vertex(ends[1].lerp(ends[0], WIDEST * fresh) + Vector3.DOWN * thick * fresh)
