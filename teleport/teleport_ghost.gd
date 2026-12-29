class_name TeleportGhost
extends Node3D

## A see-through teleport piece and the connections it would make, shown where the
## teleport tool points (TeleportAim). Owning peer only, no collision.

const ALPHA := 0.55

var _marker: TeleportMarker
var _beams: Array[TeleportBeam] = []


func _init() -> void:
	name = "TeleportGhost"
	top_level = true


func show_piece(kind: String, cell: Vector3, links: Array[TeleportLink]) -> void:
	hide_piece()
	_marker = TeleportMarker.make(kind, HudStyle.ACCENT)
	_marker.position = cell
	_marker.set_look(not links.is_empty(), ALPHA)
	add_child(_marker)
	for link in links:
		var from := TeleportMarker.tip_of(link.a.cell)
		var to := TeleportMarker.tip_of(link.b.cell)
		var beam := TeleportBeam.make(from, to, HudStyle.ACCENT, ALPHA)
		add_child(beam)
		_beams.append(beam)


func hide_piece() -> void:
	if _marker:
		_marker.queue_free()
		_marker = null
	for beam in _beams:
		beam.queue_free()
	_beams.clear()
