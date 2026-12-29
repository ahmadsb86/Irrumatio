class_name TeleportBeam
extends MeshInstance3D

## The light between the tips of two connected teleport markers, and the glowing
## core at a tip: a core is a beam with no length, so the two always match. A thin,
## warm rod that widens into the core at both ends, wrapped in a halo of the
## team's colour. The rod is solid and the halo is one flat colour lying behind
## it, so any number of beams meet in a core without a seam, whatever the drawing
## order. The light is steady; a new beam runs out from one tip to the other with a core
## at its head. Purely visual, every peer; no collision.

const WORLD_RENDER_LAYER := 1
## The same as the marker's, so the beam and its cores calm down together.
const FLASH_TIME := 0.45
## Seconds a new beam takes to reach the other tip.
const DRAW_TIME := 0.2
## Widest the halo gets round a core (REACH * GROW_MOST in the shaders).
const HALO := 0.33
const SEGMENTS := 10
## Rings along the widening part of each end, and round each end's cap.
const FLARE_RINGS := 8
const CAP_RINGS := 3

## Shared by the rod and the halo: how thick the rod is along its length.
const SHAPE_CODE := """
render_mode unshaded, shadows_disabled, skip_vertex_transform, %s;
uniform vec3 color : source_color = vec3(1.0);
uniform float run = 0.0;
uniform float lit = 1.0;
uniform float strength = 1.0;
uniform float kick = 0.0;
const vec3 WARM = vec3(1.0, 0.68, 0.28);
const float CORE = 0.043;
const float ROD = 0.01;
const float FLARE = 0.26;
// The rings of each end cover this much, past the emblem's arms.
const float END = 0.36;
// Nearer the camera by this much round a tip, so the emblem never cuts it.
const float PULL = 0.085;
// Far away the rod keeps about two pixels.
const float THINNEST = 0.0016;
// 1 in the middle of a core, 0 where the rod is just a rod.
float flare_at(float z) {
	float s = 1.0 - smoothstep(0.0, 1.0, min(z, run - z) / FLARE);
	return s * s;
}
float width_at(float z, float gap) {
	float rod = max(ROD * (1.0 + 1.5 * kick), gap * THINNEST);
	return mix(rod, max(CORE * grown_at(gap), rod), flare_at(z));
}
float pull_at(float z, float gap) {
	return min(PULL * (1.0 - smoothstep(0.19, END, min(z, run - z))), gap * 0.5);
}
"""

const ROD_SHADER := """
const float STEP = 0.01;
varying float seen;
varying float warm;
void vertex() {
	float reach = min(END, run * 0.5) * UV.y;
	float z = mix(reach, run - reach, UV.x);
	vec3 axis = (MODELVIEW_MATRIX * vec4(0.0, 0.0, z, 1.0)).xyz;
	float gap = length(axis);
	warm = mix(0.5, 1.0, flare_at(z));
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX * width_at(z, gap) + vec3(0.0, 0.0, z), 1.0)).xyz;
	seen = seen_from(gap);
	// Leans with the widening, so the light doesn't dull where it meets the core.
	float slope = (width_at(z + STEP, gap) - width_at(z - STEP, gap)) / (2.0 * STEP) * step(0.0001, reach);
	NORMAL = normalize(mat3(MODELVIEW_MATRIX) * (VERTEX - vec3(0.0, 0.0, slope)));
	// Toward the camera along the line of sight: same place on screen.
	VERTEX = at * (1.0 - pull_at(z, gap) / max(length(at), 0.001));
}
void fragment() {
	float facing = clamp(dot(normalize(NORMAL), VIEW), 0.0, 1.0);
	vec3 hot = mix(color, WARM, warm * smoothstep(0.0, 0.75, facing));
	vec3 cold = color * (0.1 + 0.3 * facing * facing);
	ALBEDO = mix(cold, hot, max(lit, kick));
#ifdef SEE_THROUGH
	ALPHA = strength * seen;
#else
	if (dissolved(FRAGCOORD.xy, seen)) {
		discard;
	}
#endif
}
"""

## Works out per pixel how near the line of sight passes to the beam, which is
## round from every side, end-on too.
const HALO_SHADER := """
const float REACH = 0.15;
varying vec3 at;
varying vec3 eye;
void vertex() {
	eye = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	vec3 tip = vec3(0.0, 0.0, UV.x * run);
	at = VERTEX * REACH * grown_at(distance(eye, tip)) + tip;
	VERTEX = (MODELVIEW_MATRIX * vec4(at, 1.0)).xyz;
}
void fragment() {
	vec3 look = normalize(at - eye);
	float across = max(dot(look.xy, look.xy), 0.000001);
	float z = clamp(eye.z - look.z * dot(eye.xy, look.xy) / across, 0.0, run);
	vec3 axis = vec3(0.0, 0.0, z);
	float gap = max(dot(axis - eye, look), 0.001);
	vec3 near = eye + look * gap;
	float off = distance(near, axis);
	float flare = flare_at(z);
	float width = width_at(z, gap);
	float reach = max(mix(0.07, REACH * grown_at(gap), flare), width * 3.0);
	float soft = max(1.0 - off / reach, 0.0);
	float glow = soft * soft * mix(0.55, 0.47, flare);
	float sheath = 0.9 * (1.0 - smoothstep(width * 0.9, width * mix(2.4, 1.35, flare), off));
	ALBEDO = mix(color, WARM, max(0.45 * flare, 0.6 * kick));
	ALPHA = clamp(max(glow, sheath) + soft * kick * 0.4, 0.0, 1.0) * max(lit, kick) * strength * seen_from(gap);
	vec4 view = VIEW_MATRIX * MODEL_MATRIX * vec4(eye + look * (gap - pull_at(z, gap)), 1.0);
	vec4 clip = PROJECTION_MATRIX * vec4(view.xyz, 1.0);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	DEPTH = clip.z / clip.w * 0.5 + 0.5;
#else
	DEPTH = clip.z / clip.w;
#endif
}
"""

static var _rod_shaders: Dictionary[bool, Shader] = {}
static var _halo_shaders: Dictionary[bool, Shader] = {}
static var _shared_mesh: ArrayMesh

var _rod := ShaderMaterial.new()
var _halo := ShaderMaterial.new()
var _flash: Tween
var _run := 0.0
## True once it has run out to its other tip (or never has to).
var _is_drawn := false


## A beam between two tips (TeleportMarker.tip_of).
static func make(from: Vector3, to: Vector3, color: Color, strength := 1.0) -> TeleportBeam:
	var beam := TeleportBeam.new()
	var run := from.distance_to(to)
	beam._run = run
	beam.mesh = _mesh()
	beam.layers = WORLD_RENDER_LAYER
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# The shader stretches the mesh, so its own bounds say nothing.
	beam.custom_aabb = AABB(Vector3.ZERO, Vector3(0.0, 0.0, run)).grow(HALO)
	var halo_code := SHAPE_CODE % "cull_front, depth_draw_never" + HALO_SHADER
	beam._halo.shader = TeleportEmblem.shader_of(_halo_shaders, halo_code, false)
	beam.set_surface_override_material(0, beam._rod)
	beam.set_surface_override_material(1, beam._halo)
	beam._set_parameter("color", color)
	beam._set_parameter("run", run)
	beam.set_look(true, strength)
	beam.position = from
	if run > 0.0:
		# Never straight up or down: linked pieces are always in different columns.
		beam.basis = Basis.looking_at(to - from, Vector3.UP, true)
	return beam


## The glowing ball a marker carries at its tip.
static func make_core(color: Color) -> TeleportBeam:
	return make(Vector3.ZERO, Vector3.ZERO, color)


func set_look(lit: bool, strength := 1.0) -> void:
	var rod_code := SHAPE_CODE % "depth_draw_always" + ROD_SHADER
	_rod.shader = TeleportEmblem.shader_of(_rod_shaders, rod_code, strength < 1.0)
	_set_parameter("lit", 1.0 if lit else 0.0)
	_set_parameter("strength", strength)


## The first time, right after make(): the new beam runs out to its other tip.
## After that: someone went through.
func flash() -> void:
	if not _is_drawn:
		_is_drawn = true
		_draw_out(0.0)
		var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
		tween.tween_method(_draw_out, 0.0, 1.0, DRAW_TIME)
		return
	if _flash:
		_flash.kill()
	_flash = create_tween()
	_flash.tween_method(set_kick, 1.0, 0.0, FLASH_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


## How much of a flash is left (1 = just now, 0 = none).
func set_kick(amount: float) -> void:
	_set_parameter("kick", amount)


# How much of the way it reaches: a shorter beam, core and all.
func _draw_out(share: float) -> void:
	_set_parameter("run", _run * share)


func _set_parameter(key: String, value: Variant) -> void:
	_rod.set_shader_parameter(key, value)
	_halo.set_shader_parameter(key, value)


# One mesh for every beam; the shaders give it its length and thickness. Surface
# 0 is the rod: VERTEX is the direction out from the axis, UV.x which end the
# ring belongs to and UV.y how far along that end's widening it is. Surface 1 is
# the box the halo is drawn in.
static func _mesh() -> ArrayMesh:
	if _shared_mesh != null:
		return _shared_mesh
	var rings := PackedVector2Array()  # UV
	var tilts := PackedFloat32Array()  # angle from the axis: 0 = its start, PI = its end
	for i in CAP_RINGS:
		rings.append(Vector2.ZERO)
		tilts.append(PI * 0.5 * i / CAP_RINGS)
	for i in FLARE_RINGS + 1:
		rings.append(Vector2(0.0, float(i) / FLARE_RINGS))
		tilts.append(PI * 0.5)
	for i in range(rings.size() - 1, -1, -1):  # the other end mirrors this one
		rings.append(Vector2(1.0, rings[i].y))
		tilts.append(PI - tilts[i])
	var rod := SurfaceTool.new()
	rod.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in rings.size():
		for segment in SEGMENTS:
			var angle := TAU * segment / SEGMENTS
			rod.set_uv(rings[i])
			rod.add_vertex(Vector3(cos(angle) * sin(tilts[i]), sin(angle) * sin(tilts[i]), -cos(tilts[i])))
	for i in rings.size() - 1:
		for segment in SEGMENTS:
			var a := i * SEGMENTS + segment
			var b := i * SEGMENTS + (segment + 1) % SEGMENTS
			for index: int in [a, a + SEGMENTS, b, b, a + SEGMENTS, b + SEGMENTS]:
				rod.add_index(index)
	_shared_mesh = rod.commit()
	_add_halo_box(_shared_mesh)
	return _shared_mesh


static func _add_halo_box(onto: ArrayMesh) -> void:
	var box := BoxMesh.new()
	box.size = Vector3.ONE * 2.0
	var arrays := box.get_mesh_arrays()
	var corners: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var ends := PackedVector2Array()
	for corner in corners:
		ends.append(Vector2(1.0 if corner.z > 0.0 else 0.0, 0.0))
	arrays[Mesh.ARRAY_TEX_UV] = ends
	arrays[Mesh.ARRAY_TANGENT] = null
	onto.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
