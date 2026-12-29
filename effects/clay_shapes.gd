class_name ClayShapes
extends RefCounted

## The bits of clay the effects throw about, made once in code: a round puff, a flat
## sliver and a lumpy crumb. All about 1 m across, flat shaded and white (ClayBurst
## colours them), a shade darker underneath so they look solid in any light.

const PUFF_ROUGH := 0.13
const ROUND_ROUGH := 0.05
const CRUMB_ROUGH := 0.34
## How dark the underside gets.
const UNDERSIDE := 0.72

static var _puff: ArrayMesh
static var _round_puff: ArrayMesh
static var _crumb: ArrayMesh
static var _sliver: ArrayMesh


## 80 triangles, for smoke and dust.
static func puff() -> ArrayMesh:
	if _puff == null:
		_puff = _lump(_cut(_ball()), PUFF_ROUGH, Vector3(1.0, 0.92, 1.0), 3)
	return _puff


## A rounder one, for a cloud that stands there for a while.
static func round_puff() -> ArrayMesh:
	if _round_puff == null:
		_round_puff = _lump(_cut(_ball()), ROUND_ROUGH, Vector3.ONE, 5)
	return _round_puff


## 20 triangles, for whatever breaks off.
static func crumb() -> ArrayMesh:
	if _crumb == null:
		_crumb = _lump(_ball(), CRUMB_ROUGH, Vector3(1.0, 0.7, 0.85), 8)
	return _crumb


## A long thin splinter along Y, pointed at both ends.
static func sliver() -> ArrayMesh:
	if _sliver == null:
		var tool := SurfaceTool.new()
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
		var waist: Array[Vector3] = []
		for i in 4:
			waist.append(Vector3(0.13, -0.12, 0.0).rotated(Vector3.UP, i * TAU / 4.0) * Vector3(1.0, 1.0, 0.6))
		for i in 4:
			var a := waist[i]
			var b := waist[(i + 1) % 4]
			add_triangle(tool, a, b, Vector3(0.0, 0.5, 0.0), a + b, Color.WHITE)
			add_triangle(tool, a, b, Vector3(0.0, -0.5, 0.0), a + b, Color.WHITE * UNDERSIDE)
		_sliver = tool.commit()
	return _sliver


## One flat triangle, turned to face `outward`.
static func add_triangle(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, outward: Vector3, color: Color) -> void:
	var normal := (b - a).cross(c - a).normalized()
	var points: Array[Vector3] = [a, c, b]  # Godot's fronts wind clockwise
	if normal.dot(outward) < 0.0:
		normal = -normal
		points = [a, b, c]
	for point in points:
		tool.set_normal(normal)
		tool.set_color(Color(color, 1.0))
		tool.add_vertex(point)


static func _lump(faces: Array[PackedVector3Array], rough: float, squash: Vector3, start: int) -> ArrayMesh:
	var random := RandomNumberGenerator.new()
	random.seed = start
	var pulls: Dictionary[Vector3, float] = {}
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face in faces:
		var corners: Array[Vector3] = []
		for corner in face:
			var key := corner.snapped(Vector3.ONE * 0.01)
			if not pulls.has(key):
				pulls[key] = random.randf_range(1.0 - rough, 1.0 + rough) * 0.5
			corners.append(corner * pulls[key] * squash)
		var middle := (corners[0] + corners[1] + corners[2]) / 3.0
		var shade := lerpf(UNDERSIDE, 1.0, smoothstep(-0.45, 0.25, middle.y)) * random.randf_range(0.95, 1.0)
		add_triangle(tool, corners[0], corners[1], corners[2], middle, Color(shade, shade, shade))
	return tool.commit()


# An icosahedron: 20 triangles on a ball of radius 1.
static func _ball() -> Array[PackedVector3Array]:
	var ring: Array[Vector3] = []
	for i in 10:
		var height := 0.5 if i % 2 == 0 else -0.5
		ring.append(Vector3(1.0, height, 0.0).normalized().rotated(Vector3.UP, i * TAU / 10.0))
	var faces: Array[PackedVector3Array] = []
	for i in 10:
		var pole := Vector3.UP if i % 2 == 0 else Vector3.DOWN
		faces.append(PackedVector3Array([ring[i], ring[(i + 1) % 10], ring[(i + 2) % 10]]))
		faces.append(PackedVector3Array([ring[i], ring[(i + 2) % 10], pole]))
	return faces


# Every side cut in four.
static func _cut(faces: Array[PackedVector3Array]) -> Array[PackedVector3Array]:
	var out: Array[PackedVector3Array] = []
	for f in faces:
		var ab := (f[0] + f[1]).normalized()
		var bc := (f[1] + f[2]).normalized()
		var ca := (f[2] + f[0]).normalized()
		out.append(PackedVector3Array([f[0], ab, ca]))
		out.append(PackedVector3Array([ab, f[1], bc]))
		out.append(PackedVector3Array([ca, bc, f[2]]))
		out.append(PackedVector3Array([ab, bc, ca]))
	return out
