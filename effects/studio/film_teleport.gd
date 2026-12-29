extends "res://effects/studio/film.gd"

## Dev only: films the teleporters and the build outline (see film.gd).


func _place(id: int, kind: String, cell: Vector3) -> void:
	me.place_teleport([id, kind, 1, cell])


func _film_link() -> void:
	await roll(Vector3(2.2, 0.5, 3.4), Vector3(4.4, -0.6, 0.5))
	_place(1, "ortho", Vector3(3, -1, 1))
	await film(0.3)
	_place(2, "ortho", Vector3(6, -1, 1))
	await film(0.5)


func _film_hop() -> void:
	_place(1, "ortho", Vector3(3, -1, 1))
	_place(2, "ortho", Vector3(6, -1, 1))
	await roll(Vector3(2.2, 0.5, 3.4), Vector3(4.4, -0.6, 0.5))
	TeleportWorld.of(self).hopped.emit(TeleportWorld.of(self).live[0])
	await film(length(0.7))


## Through the eyes of whoever arrives.
func _film_arrive() -> void:
	_place(1, "ortho", Vector3(3, -1, 1))
	_place(2, "ortho", Vector3(6, -1, 1))
	await roll(Vector3(3.1, -0.4, 1.0), Vector3(6, -0.7, 0.6), 75.0)
	TeleportWorld.of(self).hopped.emit(TeleportWorld.of(self).live[0])
	await film(length(0.7))


func _film_outline() -> void:
	var outline := BuildPreview.new()
	root.add_child(outline)
	await roll(Vector3(3.0, 1.0, 2.9), Vector3(5, -0.2, 0))
	outline.show_piece(PlacementRules.FLOOR, Vector3(5, 0, 0), 0.0)
	await film(0.25)
	outline.show_piece(PlacementRules.FLOOR, Vector3(5, 0, 1), 0.0)
	await film(0.25)
	outline.show_piece(PlacementRules.RAMP, Vector3(6, 0, 1), 0.0)
	await film(0.25)
