class_name TeleportMarker
extends Node3D

## A teleport piece standing on its floor, a sibling of the flag: its shape pressed
## into the tile (TeleportTileFx), a clay post on a stone foot and, at the tip, a
## glowing core with the shape round it as a solid that faces every viewer
## (TeleportEmblem). Beams run from tip to tip and melt into the cores. The origin is
## the floor cell. Purely visual, every peer; no collision.

const WORLD_RENDER_LAYER := 1
## The core's middle. The next floor up starts at 0.9 m and the shapes reach 0.15 m.
const TIP_HEIGHT := 0.74
const POST: ArrayMesh = preload("res://models/teleport_post.obj")
const POP_TIME := 0.25
const FLASH_TIME := 0.45
## How small a piece just placed starts.
const POP_FROM := 0.2

const POST_SHADER := """
render_mode diffuse_lambert_wrap, specular_disabled, depth_draw_always;
uniform float height = 0.74;
uniform float strength = 1.0;
const float RADIUS = 0.026;
// Far away it keeps more than a pixel.
const float THINNEST = 0.0013;
varying float seen;
void vertex() {
	COLOR.rgb = clay_of(COLOR.rgb);
	seen = 1.0;
	if (!IN_SHADOW_PASS) {
		vec3 foot = MODEL_MATRIX[3].xyz;
		vec3 nearest = foot + vec3(0.0, clamp(CAMERA_POSITION_WORLD.y - foot.y, 0.0, height), 0.0);
		float gap = distance(CAMERA_POSITION_WORLD, nearest);
		seen = seen_from(gap);
		VERTEX.xz *= max(gap * THINNEST / RADIUS, 1.0);
	}
}
void fragment() {
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 1.0;
#ifdef SEE_THROUGH
	ALPHA = strength * seen;
#else
	if (dissolved(FRAGCOORD.xy, seen)) {
		discard;
	}
#endif
}
"""

static var _post_shaders: Dictionary[bool, Shader] = {}
static var _post_looks: Dictionary[float, ShaderMaterial] = {}

var _tile: TeleportTileFx
var _post := MeshInstance3D.new()
var _emblem: TeleportEmblem
var _core: TeleportBeam
var _flash: Tween


static func make(kind: String, color: Color) -> TeleportMarker:
	var marker := TeleportMarker.new()
	marker._tile = TeleportTileFx.make(kind, color)
	marker._post.mesh = POST
	marker._post.layers = WORLD_RENDER_LAYER
	marker._emblem = TeleportEmblem.make(kind, color)
	marker._core = TeleportBeam.make_core(color)
	for part: Node3D in [marker._tile, marker._post, marker._emblem, marker._core]:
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
	_post.material_override = _post_look(strength)
	_post.cast_shadow = TeleportEmblem.shadow_of(strength)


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
	_post.scale.y = share
	for part: Node3D in [_emblem, _core]:
		part.position.y = TIP_HEIGHT * share
		part.scale = Vector3.ONE * share


static func _post_look(strength: float) -> ShaderMaterial:
	if not _post_looks.has(strength):
		var look := ShaderMaterial.new()
		look.shader = TeleportEmblem.shader_of(_post_shaders, POST_SHADER, strength < 1.0)
		look.set_shader_parameter("height", TIP_HEIGHT)
		look.set_shader_parameter("strength", strength)
		_post_looks[strength] = look
	return _post_looks[strength]
