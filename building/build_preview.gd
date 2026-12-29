class_name BuildPreview
extends Node3D

## White outline of the piece the build tool would place, red while it can't be paid. Owning peer only;
## it has no collision, so it never blocks the build ray.

const COLOR := Color(1.0, 1.0, 1.0)
const TOO_DEAR_COLOR := Color(1.0, 0.25, 0.25)
const EDGE_ALPHA := 0.9
const FILL_ALPHA := 0.12
const EDGE_THICKNESS := 0.018
const PULSE_SPEED := 6.0
# Profiles in the XY plane, extruded z -0.5..0.5, matching floor.tscn / Ramp.tscn.
const FLOOR_PROFILE: Array[Vector2] = [Vector2(-0.5, 0.0), Vector2(-0.5, -0.1), Vector2(0.5, -0.1), Vector2(0.5, 0.0)]
const RAMP_PROFILE: Array[Vector2] = [Vector2(0.5, -1.1), Vector2(-0.5, -0.1), Vector2(-0.5, 0.0), Vector2(0.5, -1.0)]

var shown_kind: String = ""  # "" when hidden; read by tests
var _floor_shape: Node3D
var _ramp_shape: Node3D
var _line_mat: StandardMaterial3D
var _fill_mat: StandardMaterial3D
var _time := 0.0


func _init() -> void:
	name = "BuildPreview"
	top_level = true  # world space, not dragged around by the player
	_line_mat = _make_material(EDGE_ALPHA)
	_line_mat.no_depth_test = true  # stays visible when the spot is inside other pieces
	_fill_mat = _make_material(FILL_ALPHA)
	_floor_shape = _make_prism(FLOOR_PROFILE)
	_ramp_shape = _make_prism(RAMP_PROFILE)
	add_child(_floor_shape)
	add_child(_ramp_shape)
	hide_piece()


func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	# Gentle pulse so the outline reads as "not built yet".
	_line_mat.albedo_color.a = EDGE_ALPHA * (0.75 + 0.25 * sin(_time * PULSE_SPEED))


## kind: "floor" or "ramp". yaw: the rotation.y the real piece would get.
func show_piece(kind: String, pos: Vector3, yaw: float, payable := true) -> void:
	var color := COLOR if payable else TOO_DEAR_COLOR
	_line_mat.albedo_color = Color(color, _line_mat.albedo_color.a)
	_fill_mat.albedo_color = Color(color, FILL_ALPHA)
	shown_kind = kind
	visible = true
	_floor_shape.visible = kind == PlacementRules.FLOOR
	_ramp_shape.visible = kind == PlacementRules.RAMP
	global_position = pos
	rotation = Vector3(0, yaw, 0)


func hide_piece() -> void:
	shown_kind = ""
	visible = false


func _make_material(alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(COLOR, alpha)
	return m


# An outlined, faintly filled prism: `pts` in the XY plane extruded z -0.5..0.5.
func _make_prism(pts: Array[Vector2]) -> Node3D:
	var root := Node3D.new()
	var n := pts.size()
	var front: Array[Vector3] = []
	var back: Array[Vector3] = []
	for p: Vector2 in pts:
		front.append(Vector3(p.x, p.y, 0.5))
		back.append(Vector3(p.x, p.y, -0.5))
	for i in n:
		var j := (i + 1) % n
		root.add_child(_make_edge(front[i], front[j]))
		root.add_child(_make_edge(back[i], back[j]))
		root.add_child(_make_edge(front[i], back[i]))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, n - 1):
		for v: Vector3 in [front[0], front[i], front[i + 1], back[0], back[i + 1], back[i]]:
			st.add_vertex(v)
	for i in n:
		var j := (i + 1) % n
		for v: Vector3 in [front[i], back[i], back[j], front[i], back[j], front[j]]:
			st.add_vertex(v)
	var fill := MeshInstance3D.new()
	fill.mesh = st.commit()
	fill.material_override = _fill_mat
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)
	return root


func _make_edge(a: Vector3, b: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = Vector3(EDGE_THICKNESS, EDGE_THICKNESS, a.distance_to(b) + EDGE_THICKNESS)
	mi.mesh = box
	mi.material_override = _line_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var dir := (b - a).normalized()
	var up := Vector3.UP if absf(dir.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	mi.transform = Transform3D(Basis.looking_at(dir, up), (a + b) * 0.5)
	return mi
