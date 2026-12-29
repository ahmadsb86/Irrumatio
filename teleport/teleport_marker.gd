class_name TeleportMarker
extends Node3D

## A teleport piece standing on its floor, a sibling of the flag: the glowing mark
## on the tile (TeleportTileFx), a slim pale pole and, at the tip, its shape as a
## solid that faces every viewer (TeleportEmblem) round a glowing core. Beams run
## from tip to tip and melt into the cores. The origin is the floor cell. Purely
## visual, every peer; no collision.

const WORLD_RENDER_LAYER := 1
## The core's middle. The next floor up starts at 0.9 m and the shapes reach 0.15 m.
const TIP_HEIGHT := 0.74
const POLE_RADIUS := 0.012
const FOOT_RADIUS := 0.045
const FOOT_TOP_RADIUS := 0.018
const FOOT_HEIGHT := 0.018
const POLE_SEGMENTS := 10
const POP_TIME := 0.25
const FLASH_TIME := 0.45
## How small a piece just placed starts.
const POP_FROM := 0.2

const POLE_SHADER := """
render_mode diffuse_lambert_wrap, specular_disabled;
uniform vec3 color : source_color = vec3(1.0);
uniform float height = 0.74;
uniform float strength = 1.0;
const float RADIUS = 0.012;
// Far away it keeps more than a pixel.
const float THINNEST = 0.0013;
varying float seen;
void vertex() {
	vec3 foot = MODEL_MATRIX[3].xyz;
	vec3 nearest = foot + vec3(0.0, clamp(CAMERA_POSITION_WORLD.y - foot.y, 0.0, height), 0.0);
	float gap = distance(CAMERA_POSITION_WORLD, nearest);
	seen = seen_from(gap);
	VERTEX.xz *= max(gap * THINNEST / RADIUS, 1.0);
}
void fragment() {
	// Partly its own light, so it stays pale on the unlit side.
	ALBEDO = color * 0.4;
	EMISSION = color * 0.7;
	ROUGHNESS = 0.6;
#ifdef SEE_THROUGH
	ALPHA = strength * seen;
#else
	if (dissolved(FRAGCOORD.xy, seen)) {
		discard;
	}
#endif
}
"""

static var _pole_shaders: Dictionary[bool, Shader] = {}
static var _pole_looks: Dictionary[float, ShaderMaterial] = {}
static var _poles: Dictionary[String, ArrayMesh] = {}

var _tile: TeleportTileFx
var _pole := MeshInstance3D.new()
var _emblem: TeleportEmblem
var _core: TeleportBeam
var _flash: Tween


static func make(kind: String, color: Color) -> TeleportMarker:
	var marker := TeleportMarker.new()
	marker._tile = TeleportTileFx.make(kind, color)
	marker._pole.mesh = _pole_mesh(kind)
	marker._pole.layers = WORLD_RENDER_LAYER
	marker._emblem = TeleportEmblem.make(kind, color)
	marker._core = TeleportBeam.make_core(color)
	for part: Node3D in [marker._tile, marker._pole, marker._emblem, marker._core]:
		marker.add_child(part)
	marker._emblem.position.y = TIP_HEIGHT
	marker._core.position.y = TIP_HEIGHT
	marker.set_look(false)
	return marker


## Where beams join a marker standing on `cell`.
static func tip_of(cell: Vector3) -> Vector3:
	return cell + Vector3.UP * TIP_HEIGHT


func tip() -> Vector3:
	return tip_of(position)


## Connected or loose; `strength` below 1 is a see-through preview.
func set_look(linked: bool, strength := 1.0) -> void:
	_tile.set_look(linked, strength)
	_emblem.set_look(linked, strength)
	_core.set_look(linked, strength)
	_pole.material_override = _pole_look(strength)


## A piece just placed grows out of its tile.
func pop_in() -> void:
	_tile.pop_in()
	_set_grown(POP_FROM)
	var tween := create_tween().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_method(_set_grown, POP_FROM, 1.0, POP_TIME)


## Someone went through.
func flash() -> void:
	_tile.flash()
	if _flash:
		_flash.kill()
	_flash = create_tween()
	_flash.tween_method(_set_kick, 1.0, 0.0, FLASH_TIME).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)


func _set_kick(amount: float) -> void:
	_emblem.set_kick(amount)
	_core.set_kick(amount)


func _set_grown(share: float) -> void:
	_pole.scale.y = share
	for part: Node3D in [_emblem, _core]:
		part.position.y = TIP_HEIGHT * share
		part.scale = Vector3.ONE * share


static func _pole_look(strength: float) -> ShaderMaterial:
	if not _pole_looks.has(strength):
		var look := ShaderMaterial.new()
		look.shader = TeleportEmblem.shader_of(_pole_shaders, POLE_SHADER, strength < 1.0)
		look.set_shader_parameter("color", FlagModel.POLE_COLOR)
		look.set_shader_parameter("height", TIP_HEIGHT)
		look.set_shader_parameter("strength", strength)
		_pole_looks[strength] = look
	return _pole_looks[strength]


static func _pole_mesh(kind: String) -> ArrayMesh:
	if not _poles.has(kind):
		var st := SurfaceTool.new()
		_add_cylinder(st, POLE_RADIUS, POLE_RADIUS, TIP_HEIGHT - TeleportEmblem.stem_of(kind))
		_add_cylinder(st, FOOT_TOP_RADIUS, FOOT_RADIUS, FOOT_HEIGHT)
		_poles[kind] = st.commit()
	return _poles[kind]


static func _add_cylinder(st: SurfaceTool, top: float, bottom: float, height: float) -> void:
	var part := CylinderMesh.new()
	part.top_radius = top
	part.bottom_radius = bottom
	part.height = height
	part.radial_segments = POLE_SEGMENTS
	part.rings = 0
	part.cap_bottom = false
	st.append_from(part, 0, Transform3D(Basis.IDENTITY, Vector3.UP * height * 0.5))
