extends Node3D
class_name BuildPreview

# Local-only hologram shown while a build button is held.
# Draws the outline of the piece that would be built, plus a highlight on the
# edge of the existing piece it latches onto. Nothing here has collision, so it
# never blocks the build raycast.

const COLOR_VALID := Color(0.35, 0.85, 1.0)
const COLOR_INVALID := Color(1.0, 0.3, 0.3)
const COLOR_EDGE := Color(1.0, 0.85, 0.2)
const EDGE_THICKNESS := 0.03
const LATCH_THICKNESS := 0.045
const FILL_ALPHA := 0.12

var _piece_root: Node3D
var _floor_shape: Node3D
var _ramp_shape: Node3D
var _latch: MeshInstance3D
var _line_mat: StandardMaterial3D
var _fill_mat: StandardMaterial3D
var _latch_mat: StandardMaterial3D
var _time := 0.0

func _ready() -> void:
	top_level = true # world-space, unaffected by the player's transform
	_line_mat = _make_material(COLOR_VALID, 0.9)
	_line_mat.no_depth_test = true # outline stays visible when the spot is behind or inside other pieces
	_fill_mat = _make_material(COLOR_VALID, FILL_ALPHA)
	_latch_mat = _make_material(COLOR_EDGE, 0.95)
	_latch_mat.no_depth_test = true # always visible, even behind the piece
	_latch_mat.render_priority = 1

	_piece_root = Node3D.new()
	add_child(_piece_root)

	# Floor: matches floor.tscn, a 1 x 0.1 x 1 slab whose top sits at y = 0.
	var floor_pts := [
		Vector2(-0.5, 0.0), Vector2(-0.5, -0.1), Vector2(0.5, -0.1), Vector2(0.5, 0.0)]
	_floor_shape = _make_prism(floor_pts)
	_piece_root.add_child(_floor_shape)

	# Ramp: matches Ramp.tscn's polygon (high end at -X, y = 0; low end at +X, y = -1).
	var ramp_pts := [
		Vector2(0.5, -1.1), Vector2(-0.5, -0.1), Vector2(-0.5, 0.0), Vector2(0.5, -1.0)]
	_ramp_shape = _make_prism(ramp_pts)
	_piece_root.add_child(_ramp_shape)

	_latch = MeshInstance3D.new()
	var bar := BoxMesh.new()
	bar.size = Vector3(1.0 + LATCH_THICKNESS, LATCH_THICKNESS, LATCH_THICKNESS)
	_latch.mesh = bar
	_latch.material_override = _latch_mat
	_latch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(_latch)

	hide_all()

func _process(delta: float) -> void:
	if not visible:
		return
	_time += delta
	# Gentle pulse so the hologram and latched edge read as "not built yet".
	var pulse := 0.75 + 0.25 * sin(_time * 6.0)
	_line_mat.albedo_color.a = 0.9 * pulse
	_latch_mat.albedo_color.a = 0.95 * pulse

## kind: "floor" or "ramp". yaw: the same rotation.y the real piece would get.
func show_piece(kind: String, pos: Vector3, yaw: float, valid: bool) -> void:
	visible = true
	_piece_root.visible = true
	_floor_shape.visible = kind == "floor"
	_ramp_shape.visible = kind == "ramp"
	_piece_root.global_position = pos
	_piece_root.rotation = Vector3(0, yaw, 0)
	var c := COLOR_VALID if valid else COLOR_INVALID
	_line_mat.albedo_color = Color(c, _line_mat.albedo_color.a)
	_fill_mat.albedo_color = Color(c, FILL_ALPHA)

## center: midpoint of the edge. normal: horizontal axis direction the edge faces
## (the edge itself runs perpendicular to it).
func show_latch(center: Vector3, normal: Vector3, valid: bool) -> void:
	_latch.visible = true
	_latch.global_position = center
	# BoxMesh's long side is X; turn it so it runs perpendicular to the normal.
	_latch.rotation = Vector3(0, 0.0 if abs(normal.z) > abs(normal.x) else PI / 2.0, 0)
	_latch_mat.albedo_color = Color(COLOR_EDGE if valid else COLOR_INVALID, _latch_mat.albedo_color.a)

func hide_all() -> void:
	visible = false
	if _latch:
		_latch.visible = false

func _make_material(c: Color, alpha: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color(c, alpha)
	return m

# Builds an outlined, faintly filled prism: a polygon in the XY plane extruded
# from z = -0.5 to z = 0.5 (the same layout the CSG pieces use).
func _make_prism(pts: Array) -> Node3D:
	var root := Node3D.new()
	var n := pts.size()
	var front: Array[Vector3] = []
	var back: Array[Vector3] = []
	for p in pts:
		front.append(Vector3(p.x, p.y, 0.5))
		back.append(Vector3(p.x, p.y, -0.5))

	# Edges: both polygon loops plus the connecting edges.
	for i in n:
		var j := (i + 1) % n
		root.add_child(_make_edge(front[i], front[j]))
		root.add_child(_make_edge(back[i], back[j]))
		root.add_child(_make_edge(front[i], back[i]))

	# Faint fill: caps (fan) and side quads.
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(1, n - 1):
		st.add_vertex(front[0]); st.add_vertex(front[i]); st.add_vertex(front[i + 1])
		st.add_vertex(back[0]); st.add_vertex(back[i + 1]); st.add_vertex(back[i])
	for i in n:
		var j := (i + 1) % n
		st.add_vertex(front[i]); st.add_vertex(back[i]); st.add_vertex(back[j])
		st.add_vertex(front[i]); st.add_vertex(back[j]); st.add_vertex(front[j])
	var fill := MeshInstance3D.new()
	fill.mesh = st.commit()
	fill.material_override = _fill_mat
	fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(fill)
	return root

func _make_edge(a: Vector3, b: Vector3) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var box := BoxMesh.new()
	var length := a.distance_to(b)
	box.size = Vector3(EDGE_THICKNESS, EDGE_THICKNESS, length + EDGE_THICKNESS)
	mi.mesh = box
	mi.material_override = _line_mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Point the box's Z axis from a to b.
	var dir := (b - a).normalized()
	var up := Vector3.UP if abs(dir.dot(Vector3.UP)) < 0.99 else Vector3.RIGHT
	mi.transform = Transform3D(Basis.looking_at(dir, up), (a + b) * 0.5)
	return mi
