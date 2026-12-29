class_name CarrierMarker
extends Node3D

## Marks the player carrying a flag, for everyone else:
##   - a flag icon over the head, drawn on top of everything (builds, smoke),
##     never smaller than MIN_SHARE of the screen's height nor bigger than MAX_SHARE;
##   - the body's silhouette in the carrier's team colour wherever something hides it;
##   - a small flag on the back.
## attach() puts them on, detach() (or leaving the tree) takes them all off
## again: the body's own materials are never touched, only material_overlay,
## which gets its old value back. While the body is hidden (your own, or one waiting
## to respawn) nothing shows. Every peer runs its own; purely visual, no RPCs.

const WORLD_RENDER_LAYER := 1
## Metres from the feet to the icon's foot, just over the head.
const ICON_HEIGHT := 0.68
## The icon's size: its real size (metres) plus a floor, as shares of the screen's height.
const ICON_SIZE := 0.17
const MIN_SHARE := 0.045
const MAX_SHARE := 0.12
## The icon grows with distance, far past its mesh's own box.
const ICON_CULL_MARGIN := 6.0
## Seconds it takes to grow in over a new carrier.
const GROW_TIME := 0.22
const SILHOUETTE_ALPHA := 0.75
## The silhouette goes over other see-through things, the icon over everything.
const MARK_PRIORITY := 100
const SILHOUETTE_PRIORITY := 101
const OUTLINE_PRIORITY := 102
const ICON_PRIORITY := 120
const BACK_BONE := "chest"
const BACK_FLAG_SCALE := 0.55
## On the back: metres from the chest bone, then leaning out and flying back and sideways.
const BACK_OFFSET := Vector3(0.0, -0.08, -0.1)
const BACK_LEAN := deg_to_rad(-16.0)
const BACK_YAW := deg_to_rad(55.0)

## Draws nothing, but marks in the stencil buffer where the body can be seen
## (nothing else uses stencil). Pulled a hair toward the camera along the line of
## sight, so it wins the depth test against the body itself without changing shape.
const MARK_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, shadows_disabled, skip_vertex_transform;
stencil_mode write, compare_always, 1;
void vertex() {
	VERTEX = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz * 0.995;
	NORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = 0.0;
}
"""
## Draws only behind something (inverted depth test) and only where there is no
## mark, so the torso in front of an arm doesn't count as hiding it. It marks as it
## goes, so overlapping parts don't add up to darker patches.
const SILHOUETTE_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_inverted, shadows_disabled;
stencil_mode read, write, compare_not_equal, 1;
uniform vec4 color : source_color = vec4(1.0);
void fragment() {
	ALBEDO = color.rgb;
	ALPHA = color.a;
}
"""
## A dark line round the silhouette, so it stands out from whatever is
## behind it. The body grown along its normals by about the same
## width on screen at any distance; the marks the silhouette left keep it outside.
const OUTLINE_SHADER := """
shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_inverted, shadows_disabled, skip_vertex_transform;
stencil_mode read, write, compare_not_equal, 1;
const vec3 INK = vec3(0.0002, 0.0006, 0.0006);
const float WIDTH = 0.005;
void vertex() {
	vec3 at = (MODELVIEW_MATRIX * vec4(VERTEX, 1.0)).xyz;
	NORMAL = normalize(MODELVIEW_NORMAL_MATRIX * NORMAL);
	VERTEX = at + NORMAL * WIDTH * min(-at.z, 12.0) / abs(PROJECTION_MATRIX[1][1]);
}
void fragment() {
	ALBEDO = INK;
	ALPHA = 0.8;
}
"""
const ICON_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_test_disabled, depth_draw_never, shadows_disabled, skip_vertex_transform;
uniform vec3 color : source_color = vec3(1.0);
uniform vec2 cloth[5];
uniform vec2 pole_top;
uniform vec2 pole_foot;
uniform float world_size = 0.17;
uniform float min_share = 0.045;
uniform float max_share = 0.12;
uniform float grown = 1.0;
const vec3 INK = vec3(0.0002, 0.0006, 0.0006);
const vec3 POLE = vec3(0.89, 0.94, 0.89);
const float OUTLINE = 0.055;
varying float fade;
void vertex() {
	vec3 at = (VIEW_MATRIX * vec4(MODEL_MATRIX[3].xyz, 1.0)).xyz;
	float away = max(-at.z, 0.01);
	float view_height = 2.0 * away / abs(PROJECTION_MATRIX[1][1]);
	float size = min(min_share + world_size / view_height, max_share) * view_height;
	VERTEX = at + vec3((VERTEX.xy + vec2(0.0, 0.5)) * size * grown, 0.0);
	NORMAL = vec3(0.0, 0.0, 1.0);
	fade = smoothstep(0.35, 0.6, away);  // gone when it would sit in your face
}
float segment(vec2 p, vec2 a, vec2 b) {
	vec2 ab = b - a;
	return length(p - a - ab * clamp(dot(p - a, ab) / dot(ab, ab), 0.0, 1.0));
}
float cloth_distance(vec2 p) {
	float d = dot(p - cloth[0], p - cloth[0]);
	float side = 1.0;
	for (int i = 0; i < 5; i++) {
		vec2 a = cloth[i];
		vec2 b = cloth[(i + 4) % 5];
		vec2 e = b - a;
		vec2 w = p - a;
		vec2 off = w - e * clamp(dot(w, e) / dot(e, e), 0.0, 1.0);
		d = min(d, dot(off, off));
		bvec3 c = bvec3(p.y >= a.y, p.y < b.y, e.x * w.y > e.y * w.x);
		if (all(c) || all(not(c))) side = -side;
	}
	return side * sqrt(d);
}
void fragment() {
	vec2 p = vec2(UV.x - 0.46, 0.5 - UV.y) * 1.12;  // the glyph leans right of its own centre
	float cloth_d = cloth_distance(p) - 0.012;
	float pole_d = segment(p, pole_top, pole_foot) - 0.032;
	float d = min(cloth_d, pole_d);
	float soft = fwidth(p.x);
	vec3 c = mix(color, POLE, 1.0 - smoothstep(-soft, soft, pole_d));
	ALBEDO = mix(c, INK, smoothstep(-soft, soft, d));
	ALPHA = (1.0 - smoothstep(OUTLINE - soft, OUTLINE + soft, d)) * fade;
}
"""

static var _icon_shader: Shader
static var _mark_shader: Shader
static var _silhouette_shader: Shader
static var _outline_shader: Shader

var _body: Node3D
var _feet: Node3D
var _icon: MeshInstance3D
var _icon_material: ShaderMaterial
var _back: BoneAttachment3D
var _grow: Tween
## The body's meshes -> the material_overlay each had before. Not a typed
## dictionary: those raise errors on keys freed with a player who left.
var _overlays: Dictionary = {}


func _init() -> void:
	name = "CarrierMarker"
	top_level = true
	process_priority = 100  # after the player has moved this frame
	visible = false
	if _icon_shader == null:
		_icon_shader = Shader.new()
		_icon_shader.code = ICON_SHADER
	_icon_material = ShaderMaterial.new()
	_icon_material.shader = _icon_shader
	_icon_material.render_priority = ICON_PRIORITY
	_icon_material.set_shader_parameter("cloth", FlagModel.GLYPH_CLOTH)
	_icon_material.set_shader_parameter("pole_top", FlagModel.GLYPH_POLE_TOP)
	_icon_material.set_shader_parameter("pole_foot", FlagModel.GLYPH_POLE_FOOT)
	_icon_material.set_shader_parameter("world_size", ICON_SIZE)
	_icon_material.set_shader_parameter("min_share", MIN_SHARE)
	_icon_material.set_shader_parameter("max_share", MAX_SHARE)
	_icon = MeshInstance3D.new()
	_icon.mesh = QuadMesh.new()
	_icon.material_override = _icon_material
	_icon.layers = WORLD_RENDER_LAYER
	_icon.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_icon.extra_cull_margin = ICON_CULL_MARGIN
	_icon.ignore_occlusion_culling = true
	add_child(_icon)


# The first marker of the match's view brings the flags' bursts (FlagFx).
func _ready() -> void:
	if get_parent() is MatchView:
		FlagFx.join(self)


## Marks this player (whose team shows as `body_color`) as carrying the flag of
## the team shown as `flag_color`. `player_body` is the
## visible body (player.gd's $Dummy), already in the tree.
func attach(player_body: Node3D, flag_color: Color, body_color: Color) -> void:
	detach()
	_body = player_body
	_feet = player_body
	_icon_material.set_shader_parameter("color", flag_color)
	var overlay := _silhouette(body_color)
	for found: Node in player_body.find_children("*", "MeshInstance3D", true, false):
		var mesh := found as MeshInstance3D
		# Not the first-person arm, nor a last flag on the back that is still being freed.
		if mesh.layers & WORLD_RENDER_LAYER and not mesh.get_parent() is FlagModel:
			_overlays[mesh] = mesh.material_overlay
			mesh.material_overlay = overlay
	var skeletons := player_body.find_children("*", "Skeleton3D", true, false)
	if not skeletons.is_empty():
		_feet = skeletons[0] as Node3D  # its origin is between the feet
		_put_on_back(skeletons[0] as Skeleton3D, flag_color)
	_follow()
	_grow_in()


func _grow_in() -> void:
	if _grow:
		_grow.kill()
	_grow = create_tween()
	var set_grown := func(share: float) -> void: _icon_material.set_shader_parameter("grown", share)
	set_grown.call(0.0)
	_grow.tween_method(set_grown, 0.0, 1.0, GROW_TIME).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)


## Takes everything off again. Safe to call when nothing is attached.
func detach() -> void:
	for mesh: Variant in _overlays:
		if is_instance_valid(mesh):  # the player may have left the game meanwhile
			(mesh as MeshInstance3D).material_overlay = _overlays[mesh] as Material
	_overlays.clear()
	if is_instance_valid(_back):
		_back.queue_free()
	_back = null
	_body = null
	_feet = null
	visible = false


func _exit_tree() -> void:
	detach()


func _process(_delta: float) -> void:
	_follow()


func _follow() -> void:
	if not is_instance_valid(_body) or not is_instance_valid(_feet):
		if visible or not _overlays.is_empty():
			detach()
		return
	visible = _body.is_visible_in_tree()
	if _feet.is_inside_tree():
		position = _feet.global_position + Vector3.UP * ICON_HEIGHT


# The passes laid over the body: MARK_SHADER, SILHOUETTE_SHADER, OUTLINE_SHADER.
static func _silhouette(color: Color) -> ShaderMaterial:
	if _silhouette_shader == null:
		_silhouette_shader = Shader.new()
		_silhouette_shader.code = SILHOUETTE_SHADER
		_outline_shader = Shader.new()
		_outline_shader.code = OUTLINE_SHADER
	var hidden := ShaderMaterial.new()
	hidden.shader = _silhouette_shader
	hidden.render_priority = SILHOUETTE_PRIORITY
	hidden.set_shader_parameter("color", Color(color, SILHOUETTE_ALPHA))
	var outline := ShaderMaterial.new()
	outline.shader = _outline_shader
	outline.render_priority = OUTLINE_PRIORITY
	hidden.next_pass = outline
	var mark := _mark()
	mark.next_pass = hidden
	return mark


static func _mark() -> ShaderMaterial:
	if _mark_shader == null:
		_mark_shader = Shader.new()
		_mark_shader.code = MARK_SHADER
	var mark := ShaderMaterial.new()
	mark.shader = _mark_shader
	mark.render_priority = MARK_PRIORITY
	return mark


func _put_on_back(skeleton: Skeleton3D, color: Color) -> void:
	if skeleton.find_bone(BACK_BONE) < 0:
		return
	_back = BoneAttachment3D.new()
	_back.bone_name = BACK_BONE
	skeleton.add_child(_back)
	var flag := FlagModel.new()
	flag.set_color(color)
	var mark := _mark()  # so the flag in front of the back doesn't count as hiding it
	for part: Node in flag.get_children():
		(part as MeshInstance3D).material_overlay = mark
	# The rig is scaled down to the player's size; undo that, so sizes here are metres.
	var rig_scale := maxf(skeleton.global_basis.get_scale().x, 0.001)
	flag.position = BACK_OFFSET / rig_scale
	flag.basis = Basis(Vector3.RIGHT, BACK_LEAN) * Basis(Vector3.UP, BACK_YAW)
	flag.scale = Vector3.ONE * BACK_FLAG_SCALE / rig_scale
	_back.add_child(flag)
