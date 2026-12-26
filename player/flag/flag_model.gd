class_name FlagModel
extends Node3D

## A flag on a pole, made in code: a pale pole with a knob and a swallowtail
## cloth that waves in a vertex shader. The origin is the pole's foot and the
## cloth flies toward +X. Used by FlagStand (home, dropped) and CarrierMarker
## (on the carrier's back). Every peer shows its own; purely visual, never
## sends RPCs. GLYPH_* is the same flag as a flat icon, shared by the icon over
## a carrier and the HUD chips so the three always match.

const WORLD_RENDER_LAYER := 1
const POLE_HEIGHT := 0.95
const POLE_RADIUS := 0.013
const KNOB_RADIUS := 0.024
const POLE_COLOR := Color(0.9, 0.92, 0.9)
## Cloth length along X and height, and how deep the swallowtail cuts in (metres).
const CLOTH_SIZE := Vector2(0.46, 0.3)
const CLOTH_NOTCH := 0.11
## Gap between the top of the cloth and the top of the pole.
const CLOTH_DROP := 0.03
## Few enough triangles to be free, enough for a smooth wave.
const COLUMNS := 14
const ROWS := 4

## The flat icon, in a unit square centred on 0 with y up.
const GLYPH_CLOTH: PackedVector2Array = [
	Vector2(-0.22, 0.42), Vector2(0.32, 0.42), Vector2(0.19, 0.225), Vector2(0.32, 0.03), Vector2(-0.22, 0.03)
]
const GLYPH_POLE_TOP := Vector2(-0.24, 0.44)
const GLYPH_POLE_FOOT := Vector2(-0.24, -0.4)

const CLOTH_SHADER := """
shader_type spatial;
render_mode cull_disabled, diffuse_lambert_wrap, specular_disabled;
uniform vec3 color : source_color = vec3(1.0);
uniform float phase = 0.0;
uniform float cloth_length = 0.46;
const float AMPLITUDE = 0.045;
const float WAVES = 7.0;
const float SPEED = 4.2;
varying float fold;
void vertex() {
	// Still at the pole, freer toward the end; lower rows lag a little.
	float reach = UV.x;
	float angle = reach * WAVES - TIME * SPEED + phase + UV.y * 0.9;
	float swing = AMPLITUDE * sqrt(reach);
	VERTEX.z += sin(angle) * swing;
	VERTEX.y -= 0.03 * reach * reach;
	float slope = cos(angle) * swing * WAVES / cloth_length;
	NORMAL = normalize(vec3(-slope, 0.0, 1.0));
	fold = sin(angle) * reach;
}
void fragment() {
	// Mostly its own light, so the team colour reads from the unlit side too,
	// with drawn folds in place of the shading that loses.
	vec3 dyed = color * (0.86 + 0.2 * fold);
	ALBEDO = dyed * 0.4;
	EMISSION = dyed * 0.8;
	ROUGHNESS = 1.0;
}
"""

static var _cloth_mesh: ArrayMesh
static var _cloth_shader: Shader
static var _pole_material: StandardMaterial3D

var _cloth_material: ShaderMaterial


func _init() -> void:
	name = "FlagModel"
	var pole := CylinderMesh.new()
	pole.top_radius = POLE_RADIUS
	pole.bottom_radius = POLE_RADIUS
	pole.height = POLE_HEIGHT
	pole.radial_segments = 10
	pole.rings = 1
	_add_part(pole, _shared_pole_material()).position.y = POLE_HEIGHT * 0.5
	var knob := SphereMesh.new()
	knob.radius = KNOB_RADIUS
	knob.height = KNOB_RADIUS * 2.0
	knob.radial_segments = 12
	knob.rings = 6
	_add_part(knob, _shared_pole_material()).position.y = POLE_HEIGHT
	_cloth_material = ShaderMaterial.new()
	_cloth_material.shader = _shared_cloth_shader()
	_cloth_material.set_shader_parameter("cloth_length", CLOTH_SIZE.x)
	_cloth_material.set_shader_parameter("phase", randf() * TAU)  # two flags never wave in step
	_add_part(_shared_cloth_mesh(), _cloth_material).position.y = POLE_HEIGHT - CLOTH_DROP


## The cloth's colour (the pole stays pale).
func set_color(c: Color) -> void:
	_cloth_material.set_shader_parameter("color", c)


func _add_part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.layers = WORLD_RENDER_LAYER
	add_child(part)
	return part


static func _shared_pole_material() -> StandardMaterial3D:
	if _pole_material == null:
		_pole_material = StandardMaterial3D.new()
		_pole_material.albedo_color = POLE_COLOR
		_pole_material.roughness = 0.6
	return _pole_material


static func _shared_cloth_shader() -> Shader:
	if _cloth_shader == null:
		_cloth_shader = Shader.new()
		_cloth_shader.code = CLOTH_SHADER
	return _cloth_shader


# A grid from the pole outward, hanging down from y 0. Rows near the middle are
# shorter, which cuts the swallowtail; UV.x is the share of the way to the free
# end, which is all the wave needs.
static func _shared_cloth_mesh() -> ArrayMesh:
	if _cloth_mesh != null:
		return _cloth_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in ROWS + 1:
		var v := float(row) / ROWS
		var length := CLOTH_SIZE.x - CLOTH_NOTCH * (1.0 - absf(v * 2.0 - 1.0))
		for column in COLUMNS + 1:
			var u := float(column) / COLUMNS
			st.set_normal(Vector3.BACK)
			st.set_uv(Vector2(u, v))
			st.add_vertex(Vector3(u * length, -v * CLOTH_SIZE.y, 0.0))
	for row in ROWS:
		for column in COLUMNS:
			var a := row * (COLUMNS + 1) + column
			var b := a + COLUMNS + 1
			for index: int in [a, a + 1, b, a + 1, b + 1, b]:
				st.add_index(index)
	_cloth_mesh = st.commit()
	return _cloth_mesh
