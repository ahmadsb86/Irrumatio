class_name BuildPreview
extends Node3D

## Soft white outline of the piece the build tool would place, red while it can't be paid. Owning peer only;
## it has no collision, so it never blocks the build ray.

const COLOR := Color(1.0, 1.0, 1.0)
const TOO_DEAR_COLOR := Color(1.0, 0.25, 0.25)
const EDGE_ALPHA := 0.9
const FILL_ALPHA := 0.12
## The outline is made of six-sided rods with a round bead on each corner.
const EDGE_RADIUS := 0.013
const BEAD_RADIUS := 0.021
const EDGE_SIDES := 6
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
	_line_mat.cull_mode = BaseMaterial3D.CULL_BACK  # a rod's far side would brighten it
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
	var lines := SurfaceTool.new()
	for i in n:
		var j := (i + 1) % n
		_add_edge(lines, front[i], front[j])
		_add_edge(lines, back[i], back[j])
		_add_edge(lines, front[i], back[i])
		_add_bead(lines, front[i])
		_add_bead(lines, back[i])
	root.add_child(_make_part(lines.commit(), _line_mat))

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, n - 1):
		for v: Vector3 in [front[0], front[i], front[i + 1], back[0], back[i + 1], back[i]]:
			st.add_vertex(v)
	for i in n:
		var j := (i + 1) % n
		for v: Vector3 in [front[i], back[i], back[j], front[i], back[j], front[j]]:
			st.add_vertex(v)
	root.add_child(_make_part(st.commit(), _fill_mat))
	return root


func _make_part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return part


# A rod between two beads: it ends where they begin, so nothing is drawn twice.
func _add_edge(into: SurfaceTool, a: Vector3, b: Vector3) -> void:
	var rod := CylinderMesh.new()
	rod.top_radius = EDGE_RADIUS
	rod.bottom_radius = EDGE_RADIUS
	rod.height = a.distance_to(b) - BEAD_RADIUS * 1.6
	rod.radial_segments = EDGE_SIDES
	rod.rings = 0
	rod.cap_top = false
	rod.cap_bottom = false
	into.append_from(rod, 0, Transform3D(Basis(Quaternion(Vector3.UP, (b - a).normalized())), (a + b) * 0.5))


func _add_bead(into: SurfaceTool, at: Vector3) -> void:
	var bead := SphereMesh.new()
	bead.radius = BEAD_RADIUS
	bead.height = BEAD_RADIUS * 2.0
	bead.radial_segments = 8
	bead.rings = 3
	into.append_from(bead, 0, Transform3D(Basis.IDENTITY, at))
