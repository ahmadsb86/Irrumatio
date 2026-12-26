class_name MintTileFx
extends Node3D

## Makes an ordinary Floor piece look like a mint: the orange prototype texture
## with a coin stamped in its middle. set_owner_color adds a glowing border in the
## holder's colour; pulse() spins a coin up out of it on a payout. It sits
## under the piece as a child (so it goes when the piece does) and never
## touches its collision or the shared floor material. Every peer dresses its
## own pieces; purely visual, never sends RPCs.

const WORLD_RENDER_LAYER := 1
## The orange grid without any lettering on it.
const TEXTURE: Texture2D = preload("res://addons/kenney_prototype_textures/orange/texture_04.png")
## A little of its own light: in the arena's shade plain orange turns brown.
const TILE_GLOW := 0.4
const COIN_FACE := Color(1.0, 0.72, 0.24)
const COIN_RIM := Color(0.95, 0.45, 0.02)
const HALF := 0.5
const THICKNESS := 0.1
## How far the skin stands off the tile, and how high the glow reaches above it.
const SKIN := 0.004
const GLOW_HEIGHT := 0.16
const COIN_RADIUS := 0.1
const COIN_THICKNESS := 0.028
const COIN_FROM := 0.06
const COIN_RISE := 0.5
const COIN_TURNS := 1.5
const PULSE_TIME := 0.8
## Share of the pulse after which the coin starts to fade.
const FADE_FROM := 0.55

const SKIN_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 owner_color : source_color = vec3(1.0);
uniform vec3 coin_face : source_color = vec3(1.0, 0.72, 0.24);
uniform float owned = 0.0;
uniform float kick = 0.0;
uniform float glow_height = 0.16;
const vec3 INK = vec3(0.09, 0.03, 0.0);
const float BORDER = 0.05;
const float GAP = 0.018;
varying vec3 at;
varying float is_top;
void vertex() {
	at = VERTEX;
	is_top = NORMAL.y;
}
float box_distance(vec2 p, float half_size) {
	vec2 q = abs(p) - half_size;
	return length(max(q, 0.0)) + min(max(q.x, q.y), 0.0);
}
void fragment() {
	float breath = 0.5 + 0.5 * sin(TIME * 2.6);
	vec3 hot = mix(owner_color, vec3(1.0), 0.15 * breath + 0.5 * kick);
	if (is_top > 0.5) {
		float edge = 0.5 - max(abs(at.x), abs(at.z));
		float soft = fwidth(edge);
		float border = (1.0 - smoothstep(BORDER - soft, BORDER + soft, edge)) * owned;
		float gap = (1.0 - smoothstep(BORDER + GAP - soft, BORDER + GAP + soft, edge)) * owned;
		float spill = exp(-edge * 11.0) * (0.45 + 0.2 * breath + 0.5 * kick) * owned;
		// The coin: a pale disc with a dark rim and a square hole.
		float r = length(at.xz);
		float coin_soft = fwidth(r);
		float disc = 1.0 - smoothstep(0.17 - coin_soft, 0.17 + coin_soft, r);
		float rim = 1.0 - smoothstep(0.012 - coin_soft, 0.012 + coin_soft, abs(r - 0.135));
		float square = 1.0 - smoothstep(-coin_soft, coin_soft, box_distance(at.xz, 0.042));
		vec3 coin = mix(mix(coin_face, vec3(1.0), 0.6 * kick), INK, max(rim, square) * 0.75);
		vec3 c = mix(coin, owner_color, (1.0 - disc));
		float a = max(disc, spill);
		c = mix(c, INK, gap);
		a = max(a, gap * 0.55);
		ALBEDO = mix(c, hot, border);
		ALPHA = max(a, border);
	} else {
		// A solid strip along the side's top edge, fading upward above it. The
		// rest of the side stays orange: from afar the sides are most of what shows.
		float up = clamp(at.y / glow_height, 0.0, 1.0);
		float glow = (1.0 - up) * (1.0 - up) * (0.42 + 0.18 * breath + 0.5 * kick);
		ALBEDO = hot;
		ALPHA = (at.y < 0.004 ? step(-0.035, at.y) : glow) * owned;
	}
}
"""

static var _tile_material: StandardMaterial3D
static var _skin_mesh: ArrayMesh
static var _skin_shader: Shader

var _skin_material: ShaderMaterial
var _kick: Tween


func _init() -> void:
	name = "MintTileFx"
	if _skin_shader == null:
		_skin_shader = Shader.new()
		_skin_shader.code = SKIN_SHADER
	_skin_material = ShaderMaterial.new()
	_skin_material.shader = _skin_shader
	_skin_material.set_shader_parameter("coin_face", COIN_FACE)
	_skin_material.set_shader_parameter("glow_height", GLOW_HEIGHT)
	var skin := MeshInstance3D.new()
	skin.mesh = _shared_skin_mesh()
	skin.material_override = _skin_material
	skin.layers = WORLD_RENDER_LAYER
	skin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(skin)


## Turns this Floor piece into a mint and returns its effects node.
static func dress(piece: Floor) -> MintTileFx:
	var mesh := piece.get_node(Floor.MESH_PATH) as MeshInstance3D
	if _tile_material == null:
		_tile_material = (mesh.get_active_material(0) as StandardMaterial3D).duplicate() as StandardMaterial3D
		_tile_material.albedo_texture = TEXTURE
		_tile_material.albedo_color = Color.WHITE
		_tile_material.emission_enabled = true
		_tile_material.emission_texture = TEXTURE
		_tile_material.emission_energy_multiplier = TILE_GLOW
	mesh.material_override = _tile_material
	var fx := MintTileFx.new()
	piece.add_child(fx)
	return fx


## Who holds it: a team colour, or null for nobody (plain orange).
func set_owner_color(c: Variant) -> void:
	_skin_material.set_shader_parameter("owned", 1.0 if c is Color else 0.0)
	if c is Color:
		_skin_material.set_shader_parameter("owner_color", c)


## One payout: the tile flashes softly and a coin rises, spins and fades.
func pulse() -> void:
	if not is_inside_tree():
		return
	if _kick:
		_kick.kill()
	_kick = create_tween()
	_kick.tween_method(_set_kick, 1.0, 0.0, PULSE_TIME * 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	var face := _coin_material(COIN_FACE)
	var rim := _coin_material(COIN_RIM)
	var coin := Node3D.new()
	add_child(coin)
	_add_disc(coin, COIN_RADIUS, COIN_THICKNESS * 0.8, rim)
	_add_disc(coin, COIN_RADIUS * 0.76, COIN_THICKNESS, face)
	coin.position.y = COIN_FROM
	coin.scale = Vector3.ONE * 0.4
	var rise := coin.create_tween().set_parallel()
	var climb := rise.tween_property(coin, "position:y", COIN_FROM + COIN_RISE, PULSE_TIME)
	climb.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(coin, "scale", Vector3.ONE, PULSE_TIME * 0.25)
	rise.tween_property(coin, "rotation:y", TAU * COIN_TURNS, PULSE_TIME)
	for mat: StandardMaterial3D in [face, rim]:
		rise.tween_property(mat, "albedo_color:a", 0.0, PULSE_TIME * (1.0 - FADE_FROM)).set_delay(
			PULSE_TIME * FADE_FROM
		)
	rise.chain().tween_callback(coin.queue_free)


func _set_kick(amount: float) -> void:
	_skin_material.set_shader_parameter("kick", amount)


static func _coin_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_ALWAYS  # or the disc inside shows through the rim
	mat.albedo_color = color
	return mat


# A disc standing on its edge, so it reads as a coin from the side.
static func _add_disc(coin: Node3D, radius: float, thickness: float, material: Material) -> void:
	var disc := CylinderMesh.new()
	disc.top_radius = radius
	disc.bottom_radius = radius
	disc.height = thickness
	disc.radial_segments = 28
	disc.rings = 1
	var part := MeshInstance3D.new()
	part.mesh = disc
	part.material_override = material
	part.layers = WORLD_RENDER_LAYER
	part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	part.rotation.x = PI * 0.5
	coin.add_child(part)


# The tile's top face, plus four walls from its underside up to the glow's top.
static func _shared_skin_mesh() -> ArrayMesh:
	if _skin_mesh != null:
		return _skin_mesh
	var out := HALF + SKIN
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var corners: Array[Vector3] = [Vector3(-1, 0, -1), Vector3(1, 0, -1), Vector3(1, 0, 1), Vector3(-1, 0, 1)]
	var top: Array[Vector3] = []
	for corner in corners:
		top.append(corner * HALF + Vector3.UP * SKIN)
	_add_quad(st, top, Vector3.UP)
	for i in 4:
		var a := corners[i] * out
		var b := corners[(i + 1) % 4] * out
		var normal := ((a + b) * 0.5).normalized()
		var low := Vector3.DOWN * THICKNESS
		var high := Vector3.UP * GLOW_HEIGHT
		_add_quad(st, [a + low, b + low, b + high, a + high], normal)
	_skin_mesh = st.commit()
	return _skin_mesh


static func _add_quad(st: SurfaceTool, points: Array[Vector3], normal: Vector3) -> void:
	for index: int in [0, 1, 2, 0, 2, 3]:
		st.set_normal(normal)
		st.add_vertex(points[index])
