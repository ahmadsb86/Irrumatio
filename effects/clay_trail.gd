class_name ClayTrail
extends MultiMeshInstance3D

## Clay bits a flying thing leaves along its way; each stays where it was dropped and
## shrinks to nothing. One call: ClayTrail.follow(self, color). It lives beside the
## thing, not under it, so the last bits finish after the thing is gone, then it frees
## itself. One draw call; the bits are a ring that is written over and over, flown by
## ClayBurst's shader. Purely visual, every peer: no collision, no RPCs.
##
##   PUFF    round puffs (a grenade's smoke)
##   SLIVER  thin streaks along the way (a fast or heavy thing)

## Bits there can be at once: enough for the fastest throw.
const BITS := 72
## Metres between two bits, and before the first one (it would sit in the thrower's face).
const PUFF_STEP := 0.095
const SLIVER_STEP := 0.13
const STARTS_AFTER := 0.7
const PUFF_LIFE := 0.45
const SLIVER_LIFE := 0.26
const PUFF_SIZE := Vector2(0.045, 0.14)
const SLIVER_SIZE := Vector3(0.26, 0.34, 0.26)
## How far off the way a puff may lie, as a share of its size.
const STRAY := 0.55
## How fast a bit drifts on along the way (m/s).
const DRIFT := 0.5
## A longer way than this in one frame is a jump, not a flight.
const JUMP := 2.5
const FLOATS := ClayBurst.FLOATS

var _target: Node3D
var _offset := Vector3.ZERO
var _kind := ClayBurst.Kind.PUFF
var _color := Color.WHITE
var _last := Vector3.ZERO
## Metres to go until the next bit.
var _until_next := STARTS_AFTER
var _next := 0
var _age := 0.0
var _last_drop := -INF
var _stopped := false


## Starts a trail behind `target` (in the tree already), `offset` metres from its origin.
static func follow(target: Node3D, color: Color, kind := ClayBurst.Kind.PUFF, offset := Vector3.ZERO) -> ClayTrail:
	assert(kind != ClayBurst.Kind.CRUMB, "crumbs have no birth time")
	var trail := ClayTrail.new()
	trail._target = target
	trail._color = color.srgb_to_linear()
	trail._kind = kind
	trail._offset = offset
	trail.top_level = true
	trail.layers = ClayBurst.WORLD_RENDER_LAYER
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	trail.material_override = ClayBurst.material_of(kind)
	var bits := MultiMesh.new()
	bits.transform_format = MultiMesh.TRANSFORM_3D
	bits.use_colors = true
	bits.use_custom_data = true
	bits.mesh = ClayShapes.puff() if kind == ClayBurst.Kind.PUFF else ClayShapes.sliver()
	bits.instance_count = BITS
	var empty := PackedFloat32Array()
	empty.resize(BITS * FLOATS)
	bits.buffer = empty
	trail.multimesh = bits
	target.get_parent().add_child(trail)
	trail.global_transform = Transform3D.IDENTITY
	trail._last = target.global_position + offset
	trail.custom_aabb = AABB(trail._last, Vector3.ZERO).grow(0.5)
	trail.set_instance_shader_parameter("age", 0.0)
	return trail


## No more bits; the ones already dropped finish.
func stop() -> void:
	_stopped = true


func _process(delta: float) -> void:
	_age += delta
	set_instance_shader_parameter("age", _age)
	if is_instance_valid(_target) and _target.is_inside_tree() and not _stopped:
		_lay_to(_target.global_position + _offset, delta)
	elif _age - _last_drop > PUFF_LIFE:
		queue_free()


# Drops bits evenly over the way since the last frame, each as old as it would be.
func _lay_to(now: Vector3, delta: float) -> void:
	var way := now - _last
	var from := _last
	_last = now
	if way.length() > JUMP or way.is_zero_approx():
		return
	var step := (PUFF_STEP if _kind == ClayBurst.Kind.PUFF else SLIVER_STEP) / ClayBurst.SHARES[Graphics.level]
	var gone := _until_next
	while gone <= way.length():
		var share := gone / way.length()
		_drop(from + way * share, way.normalized(), _age - delta * (1.0 - share))
		gone += step
	_until_next = gone - way.length()


func _drop(at: Vector3, ahead: Vector3, born: float) -> void:
	var place: Transform3D
	var life := PUFF_LIFE
	if _kind == ClayBurst.Kind.PUFF:
		var size := randf_range(PUFF_SIZE.x, PUFF_SIZE.y)
		var turn := Basis.from_euler(Vector3(randf(), randf(), randf()) * TAU)
		place = Transform3D(turn.scaled(Vector3.ONE * size), at + ClayBurst.scattered() * size * STRAY)
		life *= randf_range(0.35, 1.0)  # so the tail thins out instead of ending in a row of beads
	else:
		place = Transform3D(ClayBurst.along(ahead).scaled_local(SLIVER_SIZE), at)
		life = SLIVER_LIFE
	var speed := ahead * DRIFT
	multimesh.set_instance_transform(_next, place)
	multimesh.set_instance_color(_next, Color(_color, born))
	multimesh.set_instance_custom_data(_next, Color(speed.x, speed.y, speed.z, life))
	custom_aabb = custom_aabb.merge(AABB(at, Vector3.ZERO).grow(0.5))
	_next = (_next + 1) % BITS
	_last_drop = _age
