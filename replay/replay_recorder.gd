class_name ReplayRecorder
extends Node

## Dev only: after every physics tick of a replay (ReplayDriver), records each
## player's state and the pieces whenever they change, then writes everything
## as JSON and quits once the clip is over. Reads state only; no networking.
##
## Output layout (sim/roundtrip.py reads it):
##   fields:  names of the numbers in each player row
##   ticks:   per tick, one row of numbers per player
##   pieces:  [{tick, cells: [[x, y, z, type, owner, damaged], ...]}] on every change
##   clouds:  [{tick, cells: [[x, y, z], ...]}] smoke clouds' landing cells, on every change

const FIELDS: Array[String] = [
	"x",
	"y",
	"z",
	"vx",
	"vy",
	"vz",
	"yaw",
	"pitch",
	"on_floor",
	"health",
	"points",
	"respawn_left",
	"respawn_pending",
	"fov",
	"build_equipped",
	"knockback_timer",
	"grounded_time",
	"can_attack",
	"stun_left",
	"heavy_stunned",
	"item",
	"smoke_left",
	"impulse_left",
	"charge",
]

var players: Array[Player] = []
var out_path := ""
var total_ticks := 0
var _rows: Array = []
var _piece_log: Array = []
var _last_pieces := ""
var _cloud_log: Array = []
var _last_clouds := ""
var _tick := 0


func _physics_process(_delta: float) -> void:
	if _tick >= total_ticks:
		return
	var row: Array = []
	for p in players:
		row.append(_player_row(p))
	_rows.append(row)
	_log_pieces()
	_log_clouds()
	_tick += 1
	if _tick >= total_ticks:
		_write()
		get_tree().quit(0)


func _player_row(p: Player) -> Array:
	var input := p.player_input
	var held := p.held_items
	var build := p.build_controller
	return [
		p.global_position.x,
		p.global_position.y,
		p.global_position.z,
		p.velocity.x,
		p.velocity.y,
		p.velocity.z,
		p.rotation.y,
		p.camera.rotation.x,
		1.0 if p.movement.on_floor() else 0.0,
		p.health.current,
		float(p.points),
		p.movement.respawn_left,
		1.0 if p.respawn_pending else 0.0,
		p.camera.fov,
		1.0 if held != null and HeldItems.is_build(held.equipped) else 0.0,
		p.movement.knockback_timer,
		build.grounded_time if build != null else 0.0,
		1.0 if input != null and input.get("_can_attack") else 0.0,
		p.stun_left,
		1.0 if p.is_heavy_stunned() else 0.0,
		float(ReplayClip.ITEM_NUMBERS.get(held.equipped, 0)) if held != null else 0.0,
		float(p.smoke_left),
		float(p.impulse_left),
		maxf(float(input.get("_charge_time")), -1.0) if input != null else -1.0,
	]


func _log_pieces() -> void:
	var world := BuildWorld.of(get_tree())
	var cells: Array = []
	for cell: Vector3 in world.registry:
		cells.append(
			[
				int(cell.x),
				int(cell.y),
				int(cell.z),
				String(world.registry[cell]),
				int(world.owners.get(cell, 0)),
				1 if world.is_damaged(cell) else 0
			]
		)
	cells.sort_custom(func(a: Array, b: Array) -> bool: return str(a) < str(b))
	var key := str(cells)
	if key != _last_pieces:
		_last_pieces = key
		_piece_log.append({"tick": _tick, "cells": cells})


func _log_clouds() -> void:
	var cells: Array = []
	for cloud: Node in get_tree().root.find_children("SmokeCloud*", "Node3D", true, false):
		if cloud.is_queued_for_deletion():
			continue
		var c := (cloud as SmokeCloud).base
		cells.append([roundi(c.x), roundi(c.y), roundi(c.z)])
	cells.sort_custom(func(a: Array, b: Array) -> bool: return str(a) < str(b))
	var key := str(cells)
	if key != _last_clouds:
		_last_clouds = key
		_cloud_log.append({"tick": _tick, "cells": cells})


func _write() -> void:
	var view := get_viewport().get_visible_rect().size
	var data := {
		"fields": FIELDS, "ticks": _rows, "pieces": _piece_log, "clouds": _cloud_log, "viewport": [view.x, view.y]
	}
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		push_error("ReplayRecorder: can't write %s" % out_path)
		return
	file.store_string(JSON.stringify(data, "", false, true))
	file.close()
	print("[replay] wrote %d ticks to %s" % [_rows.size(), out_path])
