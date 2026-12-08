class_name AimGeometry
extends RefCounted

## Pure geometry for build aiming: the surface a piece shows to the player, and
## how a ray segment meets it. No scene access, so it can be unit tested.
##
## A piece is aimed at by its visible walking surface, not by a 1x1x1 cell:
##   floor keyed (x, y, z): flat square, top at y, x/z +-0.5 around the key;
##   ramp keyed (x, y, z) rising toward `e`: slope from the low edge
##   (key - e/2, height y - 1) to the high edge (key + e/2, height y).
## The thin floor slab (0.1) is treated as its top face.

const HALF := 0.5
const EPS := 1e-6


## Corners (in order around the edge) of the walking surface of a piece.
static func surface(kind: String, pos: Vector3, dir: Vector3) -> PackedVector3Array:
	if kind == PlacementRules.RAMP:
		var side := Vector3(-dir.z, 0, dir.x) * HALF  # horizontal, across the slope
		var high := pos + dir * HALF
		var low := pos - dir * HALF + Vector3.DOWN
		return PackedVector3Array([low - side, low + side, high + side, high - side])
	var y := pos.y
	return PackedVector3Array(
		[
			Vector3(pos.x - HALF, y, pos.z - HALF),
			Vector3(pos.x + HALF, y, pos.z - HALF),
			Vector3(pos.x + HALF, y, pos.z + HALF),
			Vector3(pos.x - HALF, y, pos.z + HALF),
		]
	)


## Distance t (0..max_t) at which the ray crosses the quad, or INF.
static func ray_hits_quad(quad: PackedVector3Array, origin: Vector3, dir: Vector3, max_t: float) -> float:
	var n := (quad[1] - quad[0]).cross(quad[3] - quad[0])
	var denom := n.dot(dir)
	if absf(denom) < EPS:
		return INF  # ray runs along the surface
	var t := n.dot(quad[0] - origin) / denom
	if t < 0.0 or t > max_t:
		return INF
	return t if _inside_quad(quad, n, origin + dir * t) else INF


## Shortest distance between segment a..b and the quad, and where on the
## segment (0..1) that closest point is: Vector2(distance, s).
static func segment_quad_distance(quad: PackedVector3Array, a: Vector3, b: Vector3) -> Vector2:
	var t := ray_hits_quad(quad, a, b - a, 1.0)
	if t != INF:
		return Vector2(0.0, t)
	var best := Vector2(point_quad_distance(quad, a), 0.0)
	var d_b := point_quad_distance(quad, b)
	if d_b < best.x:
		best = Vector2(d_b, 1.0)
	for i in 4:
		var c := closest_between_segments(a, b, quad[i], quad[(i + 1) % 4])
		if c.x < best.x:
			best = c
	return best


## Distance from point p to the quad (its plane inside it, else its edges).
static func point_quad_distance(quad: PackedVector3Array, p: Vector3) -> float:
	return p.distance_to(closest_point_on_quad(quad, p))


## The point of the quad nearest to p.
static func closest_point_on_quad(quad: PackedVector3Array, p: Vector3) -> Vector3:
	var n := (quad[1] - quad[0]).cross(quad[3] - quad[0]).normalized()
	var on_plane := p - n * n.dot(p - quad[0])
	if _inside_quad(quad, n, on_plane):
		return on_plane
	var best := quad[0]
	for i in 4:
		var c := Geometry3D.get_closest_point_to_segment(p, quad[i], quad[(i + 1) % 4])
		if p.distance_squared_to(c) < p.distance_squared_to(best):
			best = c
	return best


## The quad's centre.
static func center(quad: PackedVector3Array) -> Vector3:
	return (quad[0] + quad[1] + quad[2] + quad[3]) * 0.25


## Closest approach of segments p1..q1 and p2..q2: Vector2(distance, s on the first, 0..1).
static func closest_between_segments(p1: Vector3, q1: Vector3, p2: Vector3, q2: Vector3) -> Vector2:
	var pts := Geometry3D.get_closest_points_between_segments(p1, q1, p2, q2)
	var seg := q1 - p1
	var len_sq := seg.length_squared()
	var s := 0.0 if len_sq < EPS else clampf((pts[0] - p1).dot(seg) / len_sq, 0.0, 1.0)
	return Vector2(pts[0].distance_to(pts[1]), s)


static func _inside_quad(quad: PackedVector3Array, n: Vector3, p: Vector3) -> bool:
	for i in 4:
		var edge := quad[(i + 1) % 4] - quad[i]
		if edge.cross(p - quad[i]).dot(n) < -EPS:
			return false
	return true
