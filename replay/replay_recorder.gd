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
##   match_fields, match: the same for the whole match: flags, mints, the clock
##   teleports: [{tick, cells: [[x, y, z, kind, owner], ...]}] on every change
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
	"owns_bat",
	"has_bat",
	"credits",
	"bricks",
	"buy_bat",
	"buy_slide",
	"buy_impulse",
	"buy_smoke",
	"buy_cross",
	"buy_ortho",
	"buy_zone",
	"slides",
	"slide_on",
	"slide_cd",
	"bhop_count",
	"time_on_ground",
	"momentum",
	"wall_on",
	"wall_push",
	"protect",
	"swing_kept",
	"last_build",
	"stock_cross",
	"stock_ortho",
	"stock_zone",
	"capture_x",
	"capture_z",
	"capture_time",
	"bat_fly",
	"bat_x",
	"bat_y",
	"bat_z",
	"smoke_fly",
	"smoke_x",
	"smoke_y",
	"smoke_z",
	"impulse_fly",
	"impulse_x",
	"impulse_y",
	"impulse_z",
]
## The numbers in each tick's match row.
const MATCH_FIELDS: Array[String] = [
	"flag0_state",
	"flag1_state",
	"flag0_carrier",
	"flag1_carrier",
	"flag0_x",
	"flag0_y",
	"flag0_z",
	"flag1_x",
	"flag1_y",
	"flag1_z",
	"flag0_left",
	"flag1_left",
	"mint0",
	"mint1",
	"mint2",
	"mint3",
	"mint4",
	"clock0",
	"clock1",
	"clock2",
	"clock3",
	"clock4",
	"match_time",
	"win_left",
]

const MINTS := 5
const NOT_CAPTURING := -99.0

var players: Array[Player] = []
var out_path := ""
var total_ticks := 0
var _rows: Array = []
var _piece_log: Array = []
var _last_pieces := ""
var _cloud_log: Array = []
var _last_clouds := ""
var _match_rows: Array = []
var _teleport_log: Array = []
var _last_teleports := ""
var _tick := 0


func _physics_process(_delta: float) -> void:
	if _tick >= total_ticks:
		return
	for p in players:
		ReplayDriver.hide_waiting(p)
	var row: Array = []
	for p in players:
		row.append(_player_row(p))
	_rows.append(row)
	_match_rows.append(_match_row())
	_log_teleports()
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
	var row: Array = [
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
		1.0 if held != null and held.equipped == HeldItems.BUILD else 0.0,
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
	row.append_array(_loadout_row(p))
	row.append_array(_movement_row(p))
	for item: String in ["ThrownBat", "ThrownSmoke", "ThrownImpulse"]:
		row.append_array(_thrown_row(p.get_node_or_null(item) as Node3D))
	return row


func _loadout_row(p: Player) -> Array:
	var row: Array = [1.0 if p.owns_bat else 0.0, 1.0 if p.has_bat else 0.0, float(p.credits), float(p.bricks)]
	for good in ReplayClip.GOODS:
		row.append(float(ShopRules.pending_count(p.pending, good)))
	return row


func _movement_row(p: Player) -> Array:
	var move := p.movement
	var row: Array = [
		float(move.slide.left),
		1.0 if move.slide.active else 0.0,
		float(move.slide.get("_cooldown")),
		float(move.bhop_count),
		move.time_on_ground,
		1.0 if move.momentum.active else 0.0,
		1.0 if move.wall.active else 0.0,
		float(move.wall.get("_push_left")),
		p.spawn_protection_left,
		1.0 if p.player_input != null and p.player_input.get("_swing_kept") else 0.0,
		2.0 if p.build_controller.last_build == BuildController.RAMP else 1.0,
	]
	for kind in TeleportPiece.KINDS:
		row.append(float(p.held_items.count(kind)))
	var capturing := p.capture_cell != TeleportPiece.NOWHERE
	row.append(p.capture_cell.x if capturing else NOT_CAPTURING)
	row.append(p.capture_cell.z if capturing else NOT_CAPTURING)
	row.append(p.capture_time)
	return row


# A thrown thing still in the air: 1 and where it is, else zeroes.
func _thrown_row(thrown: Node3D) -> Array:
	if thrown == null or not thrown.get("flying"):
		return [0.0, 0.0, 0.0, 0.0]
	var at := thrown.global_position
	return [1.0, at.x, at.y, at.z]


func _match_row() -> Array:
	var state := MatchState.of(get_tree())
	var row: Array = []
	row.append_array(state.flag_state)
	row.append_array(state.flag_carrier)
	for at in state.flag_position:
		row.append_array([at.x, at.y, at.z])
	row.append_array(state.flag_return_left)
	for values: Dictionary in [state.mint_owner, state.mint_clock]:
		var all: Array = values.values()
		all.resize(MINTS)  # the old line has none
		row.append_array(all)
	row.append(state.match_time)
	row.append(maxf(float(players[0].get("_win_left")), 0.0))
	return row


func _log_teleports() -> void:
	var cells: Array = []
	for piece in TeleportWorld.of(get_tree()).all():
		var c := piece.cell
		cells.append([roundi(c.x), roundi(c.y), roundi(c.z), TeleportPiece.KINDS.find(piece.kind), piece.builder])
	var key := str(cells)
	if key != _last_teleports:
		_last_teleports = key
		_teleport_log.append({"tick": _tick, "cells": cells})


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
		"fields": FIELDS,
		"ticks": _rows,
		"match_fields": MATCH_FIELDS,
		"match": _match_rows,
		"teleports": _teleport_log,
		"pieces": _piece_log,
		"clouds": _cloud_log,
		"viewport": [view.x, view.y]
	}
	var file := FileAccess.open(out_path, FileAccess.WRITE)
	if file == null:
		push_error("ReplayRecorder: can't write %s" % out_path)
		return
	file.store_string(JSON.stringify(data, "", false, true))
	file.close()
	print("[replay] wrote %d ticks to %s" % [_rows.size(), out_path])
