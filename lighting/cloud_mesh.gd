class_name CloudMesh
extends RefCounted
## Builds the clay clouds' meshes: low poly blobs pushed into each other and pressed flat
## below. Only data, the same on every peer that draws. Metres; a cloud's foot is y = 0.

const PRESSED := 0.1  ## What is left of the depth below a cloud's foot.
const SQUASH := 0.8  ## A blob's height for its width.
const JITTER := 0.13  ## How far corners stray from a true ball, for a hand-made look.
const GOLDEN := 1.618034

## Each cloud's blobs: x, y, z of the middle and w the radius.
const SHAPES: Array[Array] = [
	[  # A long bank with its top off centre.
		Vector4(-6, 8, 0, 17),
		Vector4(13, 5, 3, 13),
		Vector4(-23, 4, -2, 11),
		Vector4(28, 2.5, 0, 8.5),
		Vector4(3, 2.5, 15, 10),
		Vector4(-38, 1.5, 1, 6.5),
	],
	[  # A tall heap.
		Vector4(0, 7, 0, 17),
		Vector4(5, 19, -1, 12),
		Vector4(-19, 3, 3, 11.5),
		Vector4(19, 4, -2, 11.5),
		Vector4(-6, 2, -15, 11),
		Vector4(31, 1.5, 1, 6),
	],
	[  # Two humps.
		Vector4(-15, 7, 0, 14),
		Vector4(14, 9, 1, 15.5),
		Vector4(0, 2.5, 9, 11),
		Vector4(-31, 2.5, 2, 8.5),
		Vector4(31, 3, -3, 9),
	],
	[  # A low thin streak.
		Vector4(-3, 2.5, 0, 13),
		Vector4(12, 1.5, 3, 11),
		Vector4(-17, 1.5, -2, 12),
		Vector4(26, 0.5, 0, 9),
		Vector4(-31, 0.5, 1, 9),
	],
]


static func build(shape: int) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = shape + 1
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var top := 0.0
	for blob: Vector4 in SHAPES[shape]:
		top = maxf(top, blob.y + blob.w * SQUASH)
	for blob: Vector4 in SHAPES[shape]:
		var middle := Vector3(blob.x, blob.y, blob.z)
		var ball := _ball(rng)
		for i: int in range(0, ball.size(), 3):
			var a := _press(middle + ball[i] * blob.w)
			var b := _press(middle + ball[i + 1] * blob.w)
			var c := _press(middle + ball[i + 2] * blob.w)
			var normal := (b - a).cross(c - a).normalized()
			var centre := (a + b + c) / 3.0
			if normal.dot(centre - middle) < 0.0:
				normal = -normal
			else:  # Front faces run clockwise.
				var swap := b
				b = c
				c = swap
			points.append_array([a, b, c])
			normals.append_array([normal, normal, normal])
			var height := Color(clampf(centre.y / top, 0.0, 1.0), 0.0, 0.0)
			colors.append_array([height, height, height])
	var arrays: Array = []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func _press(point: Vector3) -> Vector3:
	return point if point.y > 0.0 else Vector3(point.x, point.y * PRESSED, point.z)


## An uneven ball of 80 facets, three corners each, turned at random.
static func _ball(rng: RandomNumberGenerator) -> PackedVector3Array:
	var corners: Array[Vector3] = []
	for s: float in [-1.0, 1.0]:
		for t: float in [-GOLDEN, GOLDEN]:
			corners.append_array([Vector3(s, t, 0), Vector3(0, s, t), Vector3(t, 0, s)])
	var turn := Basis(Vector3.UP, rng.randf() * TAU) * Basis(Vector3.RIGHT, rng.randf() * TAU)
	var edge := 2.01  # Neighbours on this icosahedron are 2 apart.
	var strays: Dictionary[Vector3, Vector3] = {}
	var out := PackedVector3Array()
	for i: int in corners.size():
		for j: int in range(i + 1, corners.size()):
			for k: int in range(j + 1, corners.size()):
				var a := corners[i]
				var b := corners[j]
				var c := corners[k]
				if maxf(a.distance_to(b), maxf(b.distance_to(c), c.distance_to(a))) > edge:
					continue
				var ab := (a + b) * 0.5
				var bc := (b + c) * 0.5
				var ca := (c + a) * 0.5
				for corner: Vector3 in [a, ab, ca, ab, b, bc, ca, bc, c, ab, bc, ca]:
					if not strays.has(corner):
						var length := 1.0 + rng.randf_range(-JITTER, JITTER)
						var point := turn * corner.normalized() * length
						strays[corner] = point * Vector3(1.0, SQUASH, 1.0)
					out.append(strays[corner])
	return out
