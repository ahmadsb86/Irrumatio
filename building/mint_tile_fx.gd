class_name MintTileFx
extends Node3D

## Makes an ordinary Floor piece look like a mint: an amber clay tile with a coin set
## in its middle. set_owner_color adds a soft glowing border in the holder's
## colour; pulse() spins a clay coin up out of it on a payout. It sits
## under the piece as a child (so it goes when the piece does) and never
## touches its collision or the shared floor material. Every peer dresses its
## own pieces; purely visual, never sends RPCs.

const WORLD_RENDER_LAYER := 1
const TILE: ArrayMesh = preload("res://models/mint_tile.obj")
const COIN: ArrayMesh = preload("res://models/mint_coin.obj")
const CLAY: StandardMaterial3D = preload("res://models/clay_tile.tres")
## A little of its own light: in the arena's shade plain amber turns brown.
const TILE_GLOW := Color(0.36, 0.17, 0.03)
const HALF := 0.5
const THICKNESS := 0.1
## How far the skin stands off the tile, and how high the glow reaches above it.
const SKIN := 0.004
const GLOW_HEIGHT := 0.16
const COIN_FROM := 0.08
const COIN_RISE := 0.5
const COIN_SIZE := 1.15
const COIN_TURNS := 1.5
const PULSE_TIME := 0.8
## Share of the pulse after which the coin starts to shrink away.
const SHRINK_FROM := 0.65

const SKIN_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 owner_color : source_color = vec3(1.0);
uniform vec3 coin_light : source_color = vec3(1.0, 0.86, 0.5);
uniform float owned = 0.0;
uniform float kick = 0.0;
uniform float glow_height = 0.16;
const float BORDER = 0.062;
varying vec3 at;
varying float is_top;
void vertex() {
	at = VERTEX;
	is_top = NORMAL.y;
}
void fragment() {
	float breath = 0.5 + 0.5 * sin(TIME * 2.6);
	vec3 hot = mix(owner_color, vec3(1.0), 0.1 * breath + 0.4 * kick);
	if (is_top > 0.5) {
		// The border's inner corners are round, like something pressed in by hand.
		vec2 q = abs(at.xz) - (0.5 - BORDER - 0.06);
		float inside = 0.06 - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0);
		float soft = fwidth(inside);
		float border = (1.0 - smoothstep(-soft, soft, inside)) * owned;
		float spill = exp(-max(inside, 0.0) * 13.0) * (0.4 + 0.2 * breath + 0.4 * kick) * owned;
		// A payout lights up the coin in the middle.
		float shine = (1.0 - smoothstep(0.1, 0.4, length(at.xz))) * kick * 0.75;
		ALBEDO = mix(mix(owner_color, coin_light, shine / max(shine + spill, 0.001)), hot, border);
		ALPHA = max(max(spill, shine), border * 0.92);
	} else {
		// A solid strip along the side's top edge, fading upward above it. The
		// rest of the side stays amber: from afar the sides are most of what shows.
		float up = clamp(at.y / glow_height, 0.0, 1.0);
		float glow = (1.0 - up) * (1.0 - up) * (0.36 + 0.18 * breath + 0.4 * kick);
		ALBEDO = hot;
		ALPHA = (at.y < 0.004 ? step(-0.035, at.y) * 0.92 : glow) * owned;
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
	mesh.mesh = TILE
	mesh.material_override = _shared_tile_material()
	var fx := MintTileFx.new()
	piece.add_child(fx)
	return fx


## Who holds it: a team colour, or null for nobody (plain amber).
func set_owner_color(c: Variant) -> void:
	_skin_material.set_shader_parameter("owned", 1.0 if c is Color else 0.0)
	if c is Color:
		_skin_material.set_shader_parameter("owner_color", c)


## One payout: the tile flashes softly and a coin rises, spins and shrinks away.
func pulse() -> void:
	if not is_inside_tree():
		return
	if _kick:
		_kick.kill()
	_kick = create_tween()
	_kick.tween_method(_set_kick, 1.0, 0.0, PULSE_TIME * 0.7).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	var coin := MeshInstance3D.new()
	coin.mesh = COIN
	coin.material_override = _shared_tile_material()
	coin.layers = WORLD_RENDER_LAYER
	coin.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	coin.position.y = COIN_FROM
	coin.scale = Vector3.ONE * 0.4
	add_child(coin)
	var rise := coin.create_tween().set_parallel()
	var climb := rise.tween_property(coin, "position:y", COIN_FROM + COIN_RISE, PULSE_TIME)
	climb.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	rise.tween_property(coin, "rotation:y", TAU * COIN_TURNS, PULSE_TIME)
	var grow := rise.tween_property(coin, "scale", Vector3.ONE * COIN_SIZE, PULSE_TIME * 0.3)
	grow.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	var shrink := rise.tween_property(coin, "scale", Vector3.ONE * 0.05, PULSE_TIME * (1.0 - SHRINK_FROM))
	shrink.set_delay(PULSE_TIME * SHRINK_FROM).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
	rise.chain().tween_callback(coin.queue_free)


func _set_kick(amount: float) -> void:
	_skin_material.set_shader_parameter("kick", amount)


# The clay with some light of its own; one for all mints and their coins.
static func _shared_tile_material() -> StandardMaterial3D:
	if _tile_material == null:
		_tile_material = CLAY.duplicate() as StandardMaterial3D
		_tile_material.emission_enabled = true
		_tile_material.emission = TILE_GLOW
	return _tile_material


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
