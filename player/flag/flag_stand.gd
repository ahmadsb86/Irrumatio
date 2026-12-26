class_name FlagStand
extends Node3D

## A team's flag when nobody carries it: standing on a small base at its home
## spawn floor, or stuck askew in the floor where it was dropped, inside a thin
## ring that drains until it returns. It pops with a ring flash whenever it changes
## state. The owner calls show_home / show_dropped / hide_flag (calling again
## with the same state and place does nothing); `pos` is the point on the
## floor's top surface. Every peer shows its own; purely visual, never sends RPCs.

enum Shown { NOTHING, HOME, DROPPED }

const WORLD_RENDER_LAYER := 1
## The players come along X, so the cloth flies mostly across it.
const FLY_YAW := deg_to_rad(65.0)
const DROPPED_TILT := deg_to_rad(28.0)
const DROPPED_SCALE := 0.9
const BASE_COLOR := Color(0.16, 0.19, 0.2)
const BASE_RADIUS := 0.12
const BASE_HEIGHT := 0.04
## Rings lie this far above the floor, so they don't flicker into it.
const RING_LIFT := 0.012
const HOME_RING_SIZE := 0.46
const RETURN_RING_SIZE := 0.84
const BURST_SIZE := 1.5
const POP_TIME := 0.32
const POP_FROM := 0.45
const BURST_TIME := 0.45

const RING_SHADER := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec3 color : source_color = vec3(1.0);
uniform float share = 1.0;
uniform float alpha = 1.0;
uniform float width = 0.07;
const vec3 TRACK = vec3(0.05, 0.07, 0.07);
void fragment() {
	vec2 p = UV * 2.0 - 1.0;
	float r = length(p);
	float soft = fwidth(r);
	float middle = 1.0 - width - 0.02;
	float band = 1.0 - smoothstep(width - soft, width + soft, abs(r - middle));
	// Clockwise from the top; the track stays faintly visible where it drained.
	float turn = fract(atan(p.x, -p.y) / TAU);
	float left = share >= 0.999 ? 1.0 : 1.0 - smoothstep(share - 0.004, share + 0.004, turn);
	ALBEDO = mix(TRACK, color, left);
	ALPHA = band * alpha * mix(0.4, 1.0, left);
}
"""

static var _ring_shader: Shader

var shown := Shown.NOTHING

var _color := Color.WHITE
var _flag: FlagModel
var _base: MeshInstance3D
var _ring: MeshInstance3D
var _burst: MeshInstance3D
var _pop: Tween


func _init() -> void:
	name = "FlagStand"
	top_level = true
	visible = false
	_flag = FlagModel.new()
	add_child(_flag)
	var disc := CylinderMesh.new()
	disc.top_radius = BASE_RADIUS * 0.8
	disc.bottom_radius = BASE_RADIUS
	disc.height = BASE_HEIGHT
	disc.radial_segments = 24
	disc.rings = 1
	var dark := StandardMaterial3D.new()
	dark.albedo_color = BASE_COLOR
	_base = MeshInstance3D.new()
	_base.mesh = disc
	_base.material_override = dark
	_base.layers = WORLD_RENDER_LAYER
	_base.position.y = BASE_HEIGHT * 0.5
	add_child(_base)
	_ring = _add_ring()
	_burst = _add_ring()
	_burst.visible = false


## The team's colour, for the cloth and the rings.
func set_color(c: Color) -> void:
	_color = c
	_flag.set_color(c)
	for ring: MeshInstance3D in [_ring, _burst]:
		_material_of(ring).set_shader_parameter("color", c)


## Standing at its home, on the floor point `pos`.
func show_home(pos: Vector3) -> void:
	_show(Shown.HOME, pos)


## Dropped at the floor point `pos`; set_return_share drives its ring.
func show_dropped(pos: Vector3) -> void:
	_show(Shown.DROPPED, pos)


## Share (0..1) of the time left before a dropped flag returns home.
func set_return_share(share: float) -> void:
	if shown == Shown.DROPPED:
		_material_of(_ring).set_shader_parameter("share", clampf(share, 0.0, 1.0))


## Nothing here: the flag is carried.
func hide_flag() -> void:
	shown = Shown.NOTHING
	visible = false


func _show(state: Shown, pos: Vector3) -> void:
	if shown == state and position.is_equal_approx(pos):
		return
	shown = state
	position = pos
	visible = true
	var dropped := state == Shown.DROPPED
	_base.visible = not dropped
	# Tilted across the line of play, so the lean shows from either end. The foot
	# shifts the other way: the flag stays over the ring's middle.
	var lean := Basis(Vector3.RIGHT, DROPPED_TILT if dropped else 0.0)
	_flag.basis = lean * Basis(Vector3.UP, FLY_YAW)
	_flag.position = Vector3(0.0, 0.0, -0.14) if dropped else Vector3.ZERO
	var ring_size := RETURN_RING_SIZE if dropped else HOME_RING_SIZE
	_ring.scale = Vector3(ring_size, 1.0, ring_size)
	_material_of(_ring).set_shader_parameter("share", 1.0)
	_material_of(_ring).set_shader_parameter("width", 0.045 if dropped else 0.05)
	_material_of(_ring).set_shader_parameter("alpha", 1.0 if dropped else 0.8)
	_play_pop(DROPPED_SCALE if dropped else 1.0)


func _play_pop(full: float) -> void:
	if _pop:
		_pop.kill()
	_flag.scale = Vector3.ONE * full
	_burst.visible = false
	if not is_inside_tree():
		return
	_flag.scale = Vector3.ONE * full * POP_FROM
	_burst.visible = true
	_set_burst(0.0)
	_pop = create_tween().set_parallel()
	var grow := _pop.tween_property(_flag, "scale", Vector3.ONE * full, POP_TIME)
	grow.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	_pop.tween_method(_set_burst, 0.0, 1.0, BURST_TIME)
	_pop.chain().tween_callback(_burst.hide)


# The flash ring at `t` (0..1): snaps out and fades.
func _set_burst(t: float) -> void:
	var out := 1.0 - pow(1.0 - t, 3.0)
	var ring_size := lerpf(0.3, BURST_SIZE, out)
	_burst.scale = Vector3(ring_size, 1.0, ring_size)
	_material_of(_burst).set_shader_parameter("alpha", 1.0 - t)


func _add_ring() -> MeshInstance3D:
	if _ring_shader == null:
		_ring_shader = Shader.new()
		_ring_shader.code = RING_SHADER
	var material := ShaderMaterial.new()
	material.shader = _ring_shader
	var plane := PlaneMesh.new()
	plane.size = Vector2.ONE
	var ring := MeshInstance3D.new()
	ring.mesh = plane
	ring.material_override = material
	ring.layers = WORLD_RENDER_LAYER
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ring.position.y = RING_LIFT
	add_child(ring)
	return ring


func _material_of(ring: MeshInstance3D) -> ShaderMaterial:
	return ring.material_override as ShaderMaterial
