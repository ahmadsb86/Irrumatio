class_name TeleportGhost
extends Node3D

## A see-through teleport piece and the connections it would make, shown where the
## teleport tool points (TeleportAim). Owning peer only, no collision.

const ALPHA := 0.55

var _tile: TeleportTileFx
var _beams: Array[TeleportBeam] = []


func _init() -> void:
	name = "TeleportGhost"
	top_level = true


func show_piece(kind: String, cell: Vector3, links: Array[TeleportLink]) -> void:
	hide_piece()
	_tile = TeleportTileFx.make(kind, HudStyle.ACCENT)
	_tile.position = cell
	_tile.set_look(not links.is_empty(), ALPHA)
	add_child(_tile)
	for link in links:
		var beam := TeleportBeam.make(link.a.cell, link.b.cell, HudStyle.ACCENT, false, ALPHA)
		add_child(beam)
		_beams.append(beam)


func hide_piece() -> void:
	if _tile:
		_tile.queue_free()
		_tile = null
	for beam in _beams:
		beam.queue_free()
	_beams.clear()
