class_name FlagModel
extends Node3D

## A flag on a pole: a crooked clay pole with a knob (models/src/flag_pole.scad)
## and a thick swallowtail cloth with a stitched hem, made here, that waves in soft
## folds in a vertex shader and glows where the sun shines through it. The origin is the pole's foot and the cloth flies toward +X.
## Used by FlagStand (home, dropped) and CarrierMarker (on the carrier's back).
## Every peer shows its own; purely visual, never sends RPCs. GLYPH_* is the same
## flag as a flat icon, shared by the icon over a carrier and the HUD chips so
## the three always match.

const WORLD_RENDER_LAYER := 1
const POLE_HEIGHT := 0.95
## Cream, like the knob. The teleport markers' poles use it too.
const POLE_COLOR := Color(0.95, 0.875, 0.77)
const POLE_MESH: Mesh = preload("res://models/flag_pole.obj")
const POLE_MATERIAL: Material = preload("res://models/clay_print.tres")
## Cloth length along X and height, and how deep the swallowtail cuts in (metres).
const CLOTH_SIZE := Vector2(0.52, 0.34)
const CLOTH_NOTCH := 0.14
const CLOTH_THICKNESS := 0.028
## Gap between the top of the cloth and the top of the pole.
const CLOTH_DROP := 0.075
## Enough for round folds. ROWS is even, for the notch.
const COLUMNS := 14
const ROWS := 6

## The flat icon, in a unit square centred on 0 with y up.
const GLYPH_CLOTH: PackedVector2Array = [
	Vector2(-0.22, 0.42), Vector2(0.32, 0.42), Vector2(0.19, 0.225), Vector2(0.32, 0.03), Vector2(-0.22, 0.03)
]
const GLYPH_POLE_TOP := Vector2(-0.24, 0.44)
const GLYPH_POLE_FOOT := Vector2(-0.24, -0.4)

const CLOTH_SHADER := """
shader_type spatial;
render_mode diffuse_lambert_wrap, specular_disabled;
uniform vec3 color : source_color = vec3(1.0);
uniform float phase = 0.0;
const float AMPLITUDE = 0.062;
const float WAVES = 6.5;
const float SPEED = 3.4;
const float LAG = 1.3;
const float HEIGHT = 0.34;
const float HEM = 0.026;
const vec3 THREAD = vec3(0.89, 0.74, 0.55);
varying vec3 across;
void vertex() {
	// Still at the pole, freer toward the end; lower rows lag a little.
	float reach = UV.x;
	float angle = reach * WAVES - TIME * SPEED + phase + UV.y * LAG;
	float free = reach * (1.6 - 0.6 * reach);
	VERTEX.z += sin(angle) * AMPLITUDE * free;
	VERTEX.y -= 0.035 * reach * reach;
	// The wave's own slope, so the folds are round however few triangles there are.
	float along = AMPLITUDE * (sin(angle) * (1.6 - 1.2 * reach) + cos(angle) * WAVES * free) / UV2.y;
	float down = AMPLITUDE * cos(angle) * LAG * free / HEIGHT;
	NORMAL = normalize(vec3(-along, down, 1.0)) * sign(NORMAL.z);
	across = NORMAL;
}
void fragment() {
	// Mostly its own light, so the team colour reads from the unlit side too, with
	// the folds drawn in: parts turned to the free end or up are lighter. Measured
	// along the cloth, not toward the sun, so neither side is darker as a whole.
	vec3 dyed = color * (0.97 + 0.3 * dot(normalize(across), vec3(0.8, 0.6, 0.0)));
	// The hem: folded over and sewn, with the thread showing. Metres from the edges.
	float x = UV2.x;
	float y = UV.y * HEIGHT;
	float to_side = min(y, HEIGHT - y);
	float to_end = min(x, (UV2.y - x) * 0.77);
	float edge = min(to_side, to_end);
	float soft = max(fwidth(edge), 0.0005);
	float seam = 1.0 - smoothstep(0.0015, 0.0015 + soft, abs(edge - HEM));
	float stitch = 1.0 - smoothstep(0.0025, 0.0025 + soft, abs(edge - HEM * 0.62));
	stitch *= smoothstep(-0.15, 0.15, sin((to_side < to_end ? x : y) * 230.0));
	// Too fine to draw from far off.
	float near = 1.0 - smoothstep(0.002, 0.006, soft);
	dyed *= 1.0 - 0.22 * seam * near;
	dyed = mix(dyed, THREAD, 0.7 * stitch * near);
	ALBEDO = dyed * 0.35;
	EMISSION = dyed * 0.78;
	BACKLIGHT = dyed * 0.6;
	ROUGHNESS = 1.0;
}
"""

static var _cloth_mesh: ArrayMesh
static var _cloth_shader: Shader

var _cloth_material: ShaderMaterial


func _init() -> void:
	name = "FlagModel"
	_add_part(POLE_MESH, POLE_MATERIAL)
	_cloth_material = ShaderMaterial.new()
	_cloth_material.shader = _shared_cloth_shader()
	_cloth_material.set_shader_parameter("phase", randf() * TAU)  # two flags never wave in step
	_add_part(_shared_cloth_mesh(), _cloth_material).position.y = POLE_HEIGHT - CLOTH_DROP


## The cloth's colour (the pole keeps its own).
func set_color(c: Color) -> void:
	_cloth_material.set_shader_parameter("color", c)


func _add_part(mesh: Mesh, material: Material) -> MeshInstance3D:
	var part := MeshInstance3D.new()
	part.mesh = mesh
	part.material_override = material
	part.layers = WORLD_RENDER_LAYER
	add_child(part)
	return part


static func _shared_cloth_shader() -> Shader:
	if _cloth_shader == null:
		_cloth_shader = Shader.new()
		_cloth_shader.code = CLOTH_SHADER
	return _cloth_shader


# A slab from the pole outward, hanging down from y 0: a front, a back and the rim
# between them. The wave moves both faces alike, so it keeps its thickness. The
# middle row is shorter, which cuts the swallowtail; UV.x is the share of the way
# to the free end, UV2 the metres from the pole and the row's length, for the hem.
static func _shared_cloth_mesh() -> ArrayMesh:
	if _cloth_mesh != null:
		return _cloth_mesh
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in ROWS:
		for column in COLUMNS:
			var a := Vector2i(column, row)
			var b := Vector2i(column + 1, row)
			var c := Vector2i(column + 1, row + 1)
			var d := Vector2i(column, row + 1)
			# Diagonals toward the middle row's free end, like creases from the notch.
			var corners: Array[Vector2i] = [a, b, c, a, c, d]
			if row >= ROWS / 2.0:
				corners = [a, b, d, b, c, d]
			for i in 6:
				_add_corner(st, corners[i], 1.0)
			for i in 6:
				_add_corner(st, corners[5 - i], -1.0)
	var rim: Array[Vector2i] = []
	for column in COLUMNS:
		rim.append(Vector2i(column, 0))
	for row in ROWS:
		rim.append(Vector2i(COLUMNS, row))
	for column in COLUMNS:
		rim.append(Vector2i(COLUMNS - column, ROWS))
	for row in ROWS:
		rim.append(Vector2i(0, ROWS - row))
	for i in rim.size():
		var from := rim[i]
		var to := rim[(i + 1) % rim.size()]
		_add_corner(st, from, -1.0)
		_add_corner(st, to, -1.0)
		_add_corner(st, to, 1.0)
		_add_corner(st, from, -1.0)
		_add_corner(st, to, 1.0)
		_add_corner(st, from, 1.0)
	_cloth_mesh = st.commit()
	return _cloth_mesh


# One corner of the slab: `at` counts columns and rows, `side` is 1 on the front, -1 on the back.
static func _add_corner(st: SurfaceTool, at: Vector2i, side: float) -> void:
	var u := float(at.x) / COLUMNS
	var v := float(at.y) / ROWS
	var length := CLOTH_SIZE.x - CLOTH_NOTCH * (1.0 - absf(v * 2.0 - 1.0))
	st.set_normal(Vector3.BACK * side)
	st.set_uv(Vector2(u, v))
	st.set_uv2(Vector2(u * length, length))
	st.add_vertex(Vector3(u * length, -v * CLOTH_SIZE.y, side * CLOTH_THICKNESS * 0.5))
