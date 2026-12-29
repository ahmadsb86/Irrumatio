class_name TeleportBurst
extends RefCounted

## The clay that flies up from a teleport tile, in its team's colour: a ring of
## splinters shooting up round whoever goes through, and a little squeezed out when a
## piece is placed. TeleportTileFx calls it on every peer; purely visual.

const SLIVERS := 14
const HOP_CRUMBS := 10
const HOP_PUFFS := 7
const PLACED_CRUMBS := 10
## The splinters stand on a ring round the player.
const RING := 0.4
## How fast they shoot up (m/s; they slow down at once).
const RISE := 11.0
const RISE_CLOSE := 4.0
## Metres from the tile's post to the camera within which there are no puffs.
const IN_THE_FACE := 0.6
const PALE := Color("#fff1dc")


## Someone left or arrived here.
static func went_through(tile: Node3D, color: Color) -> void:
	if not tile.is_inside_tree():
		return
	var slivers := ClayBurst.of(ClayBurst.Kind.SLIVER)
	var count := ClayBurst.share_of(SLIVERS)
	var away := _camera_away(tile)
	var most := RISE if away else RISE_CLOSE  # below the eyes of whoever stands in it
	for i in count:
		var side := Vector3.RIGHT.rotated(Vector3.UP, (i + randf_range(-0.3, 0.3)) * TAU / count)
		var speed := Vector3.UP * randf_range(0.45, 1.0) * most + side * randf_range(0.0, 0.8)
		var size := Vector3(0.2, randf_range(0.18, 0.3), 0.2) * (1.0 if away else 0.6)
		var tone := color.lerp(PALE, randf_range(0.0, 0.45))
		slivers.add(side * RING, speed, size, randf_range(0.24, 0.38), tone, randf_range(0.0, 0.05))
	slivers.go(tile.get_parent(), tile.global_position)
	_crumbs(tile, color, HOP_CRUMBS, 2.6)
	if away:
		_puffs(tile, color)


## A piece was put down here.
static func placed(tile: Node3D, color: Color) -> void:
	if tile.is_inside_tree():
		_crumbs(tile, color, PLACED_CRUMBS, 1.8)


static func _crumbs(tile: Node3D, color: Color, count: int, rise: float) -> void:
	var crumbs := ClayBurst.of(ClayBurst.Kind.CRUMB)
	for i in ClayBurst.share_of(count):
		var side := Vector3.RIGHT.rotated(Vector3.UP, randf() * TAU)
		var speed := side * randf_range(0.3, 1.1) + Vector3.UP * randf_range(0.5, 1.0) * rise
		var size := Vector3.ONE * randf_range(0.035, 0.065)
		var tone := color.lerp(PALE, randf_range(0.0, 0.35))
		crumbs.add(side * randf_range(0.15, 0.35) + Vector3.UP * 0.02, speed, size, randf_range(0.35, 0.5), tone, 0.02)
	crumbs.go(tile.get_parent(), tile.global_position)


static func _puffs(tile: Node3D, color: Color) -> void:
	var puffs := ClayBurst.of(ClayBurst.Kind.PUFF)
	var count := ClayBurst.share_of(HOP_PUFFS)
	for i in count:
		var side := Vector3.RIGHT.rotated(Vector3.UP, (i + randf_range(-0.25, 0.25)) * TAU / count)
		var speed := side * randf_range(0.9, 1.6) + Vector3.UP * randf_range(0.1, 0.5)
		var size := Vector3.ONE * randf_range(0.09, 0.15)
		puffs.add(
			side * 0.22 + Vector3.UP * 0.05,
			speed,
			size,
			randf_range(0.3, 0.45),
			color.lerp(PALE, randf_range(0.1, 0.35))
		)
	puffs.go(tile.get_parent(), tile.global_position)


static func _camera_away(tile: Node3D) -> bool:
	var camera := tile.get_viewport().get_camera_3d()
	if camera == null:
		return true
	var off := camera.global_position - tile.global_position
	return Vector2(off.x, off.z).length() > IN_THE_FACE or off.y < 0.0 or off.y > 1.0 + IN_THE_FACE
