class_name TeleportTests
extends RefCounted

## Teleport pieces: which ones link, the server's checks, and stepping through. Run by tests/test_runner.gd. The
## test player "1" is also the server and starts on floor (0, -1, 0) facing -Z.

const TESTS: Array[String] = [
	"test_which_pieces_link",
	"test_nothing_interferes",
	"test_server_checks_a_placement",
	"test_moving_a_piece",
	"test_only_the_owner_picks_up",
	"test_teleport_floor_cannot_be_broken_or_buried",
	"test_a_hit_teleports_the_way_you_look",
	"test_hitting_from_the_air_and_beside",
	"test_what_does_not_teleport",
	"test_flight_carries_on",
	"test_others_see_the_hop",
	"test_enemy_pieces_do_nothing",
	"test_buying_teleports",
	"test_buttons_place_and_pick_up",
	"test_the_floor_in_front_is_picked",
	"test_none_near_the_spawns",
	"test_capturing",
	"test_what_ends_a_capture",
	"test_the_capture_key",
]
const Y := -1.0
const STANDING := Vector3(0, GridBody.FEET_BELOW_ORIGIN, 0)
const ENEMY := 2
## Far enough along Z from the spawns for pieces to be placed.
const AWAY := 20

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# --- helpers -----------------------------------------------------------------


# A 13 x 13 field of floors the test player built, and a clean board.
func _field(middle_z := 0) -> void:
	var floors: Dictionary = {}
	var builders: Dictionary = {}
	for x in range(-6, 7):
		for z in range(middle_z - 6, middle_z + 7):
			floors[Vector3(x, Y, z)] = PlacementRules.FLOOR
			builders[Vector3(x, Y, z)] = 1
	BuildWorld.of(t).apply_snapshot(floors, builders)
	# add_piece keeps no builder for the arena's own cells; these are ours here.
	BuildWorld.of(t).owners = builders
	t.player._server_clear_teleport_stock()
	t.player.set_teleports([])


func _world() -> TeleportWorld:
	return TeleportWorld.of(t)


func _put(kind: String, cell: Vector3, builder := 1) -> TeleportPiece:
	var piece := TeleportPiece.make(_world().take_id(), kind, builder)
	piece.cell = cell
	_world().place(piece)
	return piece


func _frames(count: int) -> void:
	for i in count:
		await t.physics_frame


func _stand(cell: Vector3) -> void:
	t.player.velocity = Vector3.ZERO
	t.player.global_position = cell + STANDING
	await _frames(3)


# Stands on `cell` and hits it.
func _use(cell: Vector3) -> void:
	await _stand(cell)
	await _swing_down(false)


# Swings the bat at what is straight under the player.
func _swing_down(heavy: bool) -> void:
	t.player.camera.rotation.x = -PI * 0.49
	t.player.has_bat = true
	await _frames(1)
	t.player.perform_attack_attempt(heavy)
	t.player.camera.rotation.x = 0.0
	await _frames(2)


func _is_on(cell: Vector3) -> bool:
	return TeleportRules.flat(t.player.global_position.round()) == TeleportRules.flat(cell)


# --- tests -------------------------------------------------------------------


func test_which_pieces_link() -> bool:
	_field()
	for case: Array in [
		[TeleportPiece.ORTHO, Vector3(5, Y, 0), true],
		[TeleportPiece.ORTHO, Vector3(4, Y, 4), false],
		[TeleportPiece.CROSS, Vector3(4, Y, -4), true],
		[TeleportPiece.CROSS, Vector3(5, Y, 0), false],
		[TeleportPiece.ZONE, Vector3(1, Y, 1), true],
		[TeleportPiece.ZONE, Vector3(2, Y, 0), false],
	]:
		t.player.set_teleports([])
		_put(case[0] as String, Vector3(0, Y, 0))
		_put(TeleportPiece.ZONE, case[1] as Vector3)  # a zone reaches no further than its neighbours
		t.check_eq(_world().live.size(), int(case[2] as bool), "%s to %s" % [case[0], case[1]])
	t.player.set_teleports([])
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(0, Y + 3, 5))
	t.check_eq(_world().live.size(), 1, "pieces on different levels link")
	return true


func test_nothing_interferes() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(-3, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(3, Y, 0))
	_put(TeleportPiece.ZONE, Vector3(1, Y, 0), ENEMY)
	t.check_eq(_world().live.size(), 1, "an enemy piece on the line changes nothing")
	_put(TeleportPiece.ORTHO, Vector3(0, Y, -3), ENEMY)
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 3), ENEMY)
	t.check_eq(_world().live.size(), 2, "nor does an enemy link across it")
	t.check_eq(TeleportView.of(t).beams.size(), 2, "both show")
	await _use(Vector3(-3, Y, 0))
	t.check(_is_on(Vector3(3, Y, 0)), "and it still takes you across")
	_put(TeleportPiece.ZONE, Vector3(-1, Y, 0))
	t.check_eq(_world().live.size(), 4, "an own piece in between links to both ends")
	t.player.rotation.y = -PI / 2  # toward +X
	await _use(Vector3(-3, Y, 0))
	t.check(_is_on(Vector3(-1, Y, 0)), "of two straight ahead the nearer one is next")
	_world().lift(Vector3(0, Y, 3))
	t.check_eq(TeleportView.of(t).tiles.size(), 5, "a lifted piece is gone from view")
	return true


func test_server_checks_a_placement() -> bool:
	_field(AWAY)
	await _stand(Vector3(0, Y, AWAY))
	var p := t.player
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, AWAY))
	t.check_eq(_world().pieces.size(), 0, "nothing in stock, nothing placed")
	p._server_stock_teleports({TeleportPiece.CROSS: 2})
	t.check_eq(p.held_items.count(HeldItems.CROSS), 2, "the hand knows the stock")
	p.request_place_teleport.rpc_id(1, "nonsense", Vector3(1, Y, AWAY))
	p.request_place_teleport.rpc_id(1, TeleportPiece.ZONE, Vector3(1, Y, AWAY))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y + 1, AWAY))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(60, Y, AWAY))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(NAN, Y, AWAY))
	t.check_eq(_world().pieces.size(), 0, "wrong kind, no floor, too far: refused")
	p.set_stunned(0.5, false)
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(-1, Y, AWAY))
	t.check_eq(_world().pieces.size(), 0, "refused while stunned")
	p.stun_left = 0.0
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(-1, Y, AWAY))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(-1, Y, AWAY))
	t.check_eq(_world().pieces.size(), 1, "your own free floor takes one")
	t.check_eq(p.teleport_stock.size(), 1, "and it leaves the stock")
	BuildWorld.of(t).owners[Vector3(1, Y, AWAY + 1)] = ENEMY
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, AWAY + 1))
	t.check(_world().has_piece(Vector3(1, Y, AWAY + 1)), "and so does one the enemy built")
	var mint := SeedLayout.HOST_MINTS[1]
	BuildWorld.of(t).add_piece(mint, PlacementRules.FLOOR)
	t.check(not _world().can_place(mint, BuildWorld.of(t)), "a mint is nobody's build")
	return true


func test_moving_a_piece() -> bool:
	_field(AWAY)
	await _stand(Vector3(0, Y, AWAY))
	t.player._server_stock_teleports({TeleportPiece.ORTHO: 1})
	t.player.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, Vector3(1, Y, AWAY))
	t.player.request_lift_teleport.rpc_id(1, Vector3(1, Y, AWAY))
	t.check(_world().pieces.is_empty() and t.player.teleport_stock.size() == 1, "picked up, back in stock")
	t.player._server_equip()
	t.check_eq(t.player.teleport_stock.size(), 1, "a death keeps the stock")
	t.player.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, Vector3(0, Y, AWAY + 1))
	t.check(_world().has_piece(Vector3(0, Y, AWAY + 1)), "and it goes down somewhere else")
	return true


func test_only_the_owner_picks_up() -> bool:
	_field()
	await _stand(Vector3(0, Y, 0))
	_put(TeleportPiece.ZONE, Vector3(1, Y, 0), ENEMY)
	t.player.request_lift_teleport.rpc_id(1, Vector3(1, Y, 0))
	t.check(_world().has_piece(Vector3(1, Y, 0)), "an enemy piece stays")
	return true


func test_teleport_floor_cannot_be_broken_or_buried() -> bool:
	_field()
	await _stand(Vector3(0, Y, 0))
	var cell := Vector3(1, Y, 0)
	_put(TeleportPiece.CROSS, cell)
	t.break_piece(t.player, cell)
	t.player._server_hit_piece(cell, true)
	t.check(BuildWorld.of(t).has_piece(cell), "no swing or thrown bat breaks its floor")
	t.player.request_ramp.rpc_id(1, cell + Vector3.UP, Vector3(1, 0, 0))
	t.check(not BuildWorld.of(t).has_piece(cell + Vector3.UP), "no ramp goes on top of it")
	_world().lift(cell)
	t.break_piece(t.player, cell)
	t.check(not BuildWorld.of(t).has_piece(cell), "without the piece it breaks again")
	return true


func test_a_hit_teleports_the_way_you_look() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.CROSS, Vector3(5, Y, 0))
	_put(TeleportPiece.CROSS, Vector3(0, Y, -5))
	for look: Array in [[0.3, Vector3(0, Y, -5)], [-PI * 0.4, Vector3(5, Y, 0)], [PI, Vector3(5, Y, 0)]]:
		t.player.rotation.y = look[0]
		await _use(Vector3(0, Y, 0))
		if look[0] != PI:  # facing away from both, either will do
			t.check(_is_on(look[1] as Vector3), "facing %.1f goes to %s" % look)
		t.check(not _is_on(Vector3(0, Y, 0)), "it always goes somewhere")
	await _stand(Vector3(2, Y, 2))
	await _stand(Vector3(0, Y, 0))
	await _frames(30)
	t.check(_is_on(Vector3(0, Y, 0)), "without a swing it goes nowhere")
	return true


func test_hitting_from_the_air_and_beside() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(-5, Y, 0))
	await _stand(Vector3(0, Y, 0))
	t.player.global_position.y += 1.0
	await _swing_down(true)
	t.check(_is_on(Vector3(-5, Y, 0)), "a heavy hit from the air takes it through")
	t.check(t.player.global_position.y > Y + 1.0, "and it comes out as high up")
	t.player.rotation.y = 0.0  # toward -Z, at the piece ahead
	await _stand(Vector3(0, Y, 1))
	t.player.camera.rotation.x = -0.5
	await _frames(1)
	t.player.perform_attack_attempt(false)
	t.player.camera.rotation.x = 0.0
	await _frames(2)
	t.check(_is_on(Vector3(-5, Y, 0)), "from the tile beside it too")
	t.player.global_position = Vector3(0, Y - 1.5, 0)
	t.player.teleport_step.hit(Vector3(0, Y, 0))
	t.check(t.player.global_position.y > Y, "hit from below, it comes out on top")
	return true


func test_what_does_not_teleport() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(5, Y, 0))
	await _stand(Vector3(0, Y, 0))
	t.player.has_bat = false
	t.check(not t.player.teleport_step.hit(Vector3(0, Y, 0)), "fists don't")
	t.player.has_bat = true
	t.player.rotation.y = 0.0
	t.player.camera.rotation.x = -0.5
	var other := (load("res://player.tscn") as PackedScene).instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	other.set_physics_process(false)
	other.global_position = t.player.global_position + Vector3(0, 0, -0.6)
	await _frames(2)
	t.check(MeleeHitArea.find_target(t.player) == other, "an opponent is in the way of the swing")
	t.player.perform_attack_attempt(false)
	t.check(_is_on(Vector3(0, Y, 0)), "a swing that hits a player doesn't")
	t.player.camera.rotation.x = 0.0
	other.free()
	return true


func test_flight_carries_on() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, -1))
	_put(TeleportPiece.ORTHO, Vector3(-5, Y, -1))
	t.player.rotation.y = 0.0
	var movement := t.player.movement
	await _stand(Vector3(0, Y, 1))
	movement.keys.scripted = true
	movement.keys.held_keys[KEY_W] = true
	movement.keys.held_keys[KEY_SPACE] = true
	movement.keys.held_actions[&"ui_accept"] = true
	movement.bhop_count = 4
	movement.grid.on_floor = false
	t.player.global_position = Vector3(0, Y + 0.05, -0.55) + STANDING
	t.player.velocity = Vector3(0, -1.0, -AirMomentum.MAX_SPEED)
	movement.prev_h_speed = AirMomentum.MAX_SPEED
	movement.momentum.active = true
	t.player.has_bat = true
	t.check(t.player.teleport_step.hit(Vector3(0, Y, -1)), "hit in flight, it goes through")
	await _frames(12)
	t.check(t.player.global_position.x < -3.0, "and is there")
	var flat_speed := TeleportRules.flat(t.player.velocity).length()
	t.check(is_equal_approx(flat_speed, AirMomentum.MAX_SPEED), "the flight's speed is kept (%.2f)" % flat_speed)
	t.check(movement.momentum.active and movement.bhop_count == 5, "and the hop counts (%d)" % movement.bhop_count)
	t.check(t.player.velocity.y > 0.0, "already on the next hop")
	return true


func test_others_see_the_hop() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(5, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(5, Y, 2))
	var far := Vector3(-MeleeHitArea.BREAK_RANGE, Y, 0)
	var link := _world().link_near(far, Vector3(4.7, Y, 0), 0)
	t.check(link != null and link.a.cell == Vector3(0, Y, 0), "from as far as a bat reaches")
	t.check(_world().link_near(far, Vector3(3, Y, 0), 0) == null, "not when it ends beside the other one")
	t.check(_world().link_near(far, Vector3(4.7, Y, 0), 1) == null, "nor for the other team")
	return true


func test_enemy_pieces_do_nothing() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0), ENEMY)
	_put(TeleportPiece.ORTHO, Vector3(5, Y, 0), ENEMY)
	t.check_eq(_world().live.size(), 1, "the enemy's are linked")
	await _use(Vector3(0, Y, 0))
	t.check(_is_on(Vector3(0, Y, 0)), "but take you nowhere")
	return true


func test_buying_teleports() -> bool:
	_field(AWAY)
	var p := t.player
	p.credits = 1000
	p.pending = {}
	for i in 3:
		p.request_buy.rpc_id(1, TeleportPiece.CROSS)
	t.check_eq(p.pending[TeleportPiece.CROSS], ShopRules.MAX_PER_TELEPORT, "two of a kind at most")
	t.check_eq(p.credits, 1000 - 2 * ShopRules.CROSS_PRICE, "at their price")
	p.request_refund.rpc_id(1, TeleportPiece.CROSS)
	p._server_equip()
	t.check(p.teleport_stock.size() == 1 and p.pending.is_empty(), "handed over at the spawn")
	await _stand(Vector3(0, Y, AWAY))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, AWAY))
	p.request_buy.rpc_id(1, TeleportPiece.CROSS)
	p.request_buy.rpc_id(1, TeleportPiece.CROSS)
	t.check_eq(p.pending[TeleportPiece.CROSS], 1, "a placed one counts toward the limit")
	p._server_reset_wallet()
	t.check(p.teleport_stock.is_empty(), "a new match clears the stock")
	return true


func test_buttons_place_and_pick_up() -> bool:
	_field(AWAY)
	await _stand(Vector3(0, Y, AWAY))
	var p := t.player
	p._server_stock_teleports({TeleportPiece.CROSS: 1, TeleportPiece.ZONE: 1})
	p.rotation.y = 0.0
	p.camera.rotation.x = -0.5  # at the floor ahead
	_press_key(HeldItems.KEYS[HeldItems.ZONE])
	_press_key(HeldItems.KEYS[HeldItems.CROSS])
	t.check_eq(p.held_items.equipped, HeldItems.CROSS, "its key takes the cross out")
	await _frames(3)
	var cell := Vector3(0, Y, AWAY - 1)
	t.check_eq(p.teleport_aim.outline.shown_kind, "floor", "the floor aimed at is outlined")
	_press_button(MOUSE_BUTTON_LEFT)
	t.check(_world().has_piece(cell) and _world().pieces[cell].kind == TeleportPiece.CROSS, "left click places it")
	t.check_eq(p.held_items.equipped, HeldItems.ZONE, "the last cross placed, the zone held before comes back")
	await _frames(2)
	_press_button(MOUSE_BUTTON_LEFT)
	t.check_eq(_world().pieces.size(), 1, "not on a taken floor")
	_press_button(MOUSE_BUTTON_RIGHT)
	t.check(not _world().has_piece(cell) and p.teleport_stock.size() == 2, "right click picks it up")
	t.check_eq(p.held_items.equipped, HeldItems.CROSS, "and what was picked up comes to hand")
	return true


func test_the_floor_in_front_is_picked() -> bool:
	_field(AWAY)
	var p := t.player
	await _stand(Vector3(0, Y, AWAY))
	p._server_stock_teleports({TeleportPiece.ORTHO: 1})
	_put(TeleportPiece.ORTHO, Vector3(4, Y, AWAY - 1))
	_press_key(HeldItems.KEYS[HeldItems.ORTHO])
	for look: Array in [[0.0, Vector3(0, Y, AWAY - 1)], [PI * 0.5, Vector3(-1, Y, AWAY)]]:
		p.rotation.y = look[0]
		for pitch: float in [0.0, 1.2]:
			p.camera.rotation.x = pitch
			await _frames(3)
			t.check_eq(p.teleport_aim.place_cell(), look[1], "facing %.1f, looking up %.1f" % [look[0], pitch])
	p.camera.rotation.x = -PI * 0.49
	await _frames(3)
	t.check_eq(p.teleport_aim.place_cell(), Vector3(0, Y, AWAY), "the floor looked at comes first")
	p.rotation.y = 0.0
	p.camera.rotation.x = 0.0
	await _frames(3)
	var map := p.player_hud.minimap
	map.update(p, 0.0)
	t.check_eq(map.plan.cell if map.plan else null, Vector3(0, Y, AWAY - 1), "the minimap shows it there")
	t.check_eq(map.plan_links.size(), 1, "with the connection it would make")
	t.check_eq(map.links.size(), 0, "which is not made yet")
	BuildWorld.of(t).remove_piece(Vector3(0, Y, AWAY - 1))
	await _frames(3)
	map.update(p, 0.0)
	t.check(p.teleport_aim.place_cell() == null and map.plan == null, "no floor in front, nothing shows")
	p.held_items.equip(HeldItems.BAT)
	p._server_clear_teleport_stock()
	return true


func test_none_near_the_spawns() -> bool:
	_field()
	await _stand(Vector3(3, Y, 0))
	t.player._server_stock_teleports({TeleportPiece.ZONE: 2})
	for cell: Vector3 in [Vector3(0, Y, 0), Vector3(5, Y, 0), Vector3(5, Y, 5), Vector3(-5, Y, 2)]:
		t.player.request_place_teleport.rpc_id(1, TeleportPiece.ZONE, cell)
	t.check_eq(_world().pieces.size(), 0, "refused up to five cells from a spawn, diagonals too")
	t.player.request_place_teleport.rpc_id(1, TeleportPiece.ZONE, Vector3(6, Y, 0))
	t.check_eq(_world().pieces.size(), 1, "the sixth is free")
	var far := SeedLayout.team_spawn_cell(1)
	t.check(TeleportRules.near_spawn(far + Vector3(-5, 3, 5)), "the other spawn's too, at any height")
	t.check(not TeleportRules.near_spawn(far + Vector3(-6, 0, 0)), "and no further")
	var high := Vector3(1, Y + 2, 1)
	var marks := SpawnBanMarks.spots({high: "floor", Vector3(2, Y + 1, 2): "ramp:1,0,0"})
	t.check_eq(marks.size(), 2 * 11 * 11 - 1, "a mark on every square refused, but for a ramp's")
	t.check(marks.all(TeleportRules.near_spawn), "and on no other")
	t.check(high in marks and not Vector3(1, Y, 1) in marks, "on top of what is built there")
	return true


func test_capturing() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0), ENEMY)
	_put(TeleportPiece.ORTHO, Vector3(5, Y, 0), ENEMY)
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 5))
	var p := t.player
	await _stand(Vector3(1, Y, 0))
	p.movement.keys.scripted = true
	p.movement.keys.held_keys[PlayerInput.CAPTURE_KEY] = true
	var ticks := roundi(TeleportRules.CAPTURE_TIME * Engine.physics_ticks_per_second)
	await _frames(ticks - 10)
	t.check_eq(p.capture_cell, Vector3(0, Y, 0), "the one beside it is being captured")
	t.check_eq(_world().pieces[Vector3(0, Y, 0)].builder, ENEMY, "not yet its own")
	await _frames(20)
	t.check_eq(_world().pieces[Vector3(0, Y, 0)].builder, 1, "now it is")
	t.check(p.capture_cell == TeleportPiece.NOWHERE and p.capture_time == 0.0, "and the capture is over")
	t.check_eq(p.teleports_owned()[TeleportPiece.ORTHO], 2, "it counts as owned")
	t.check(_world().live.size() == 1 and _world().live[0].team() == 0, "linked with the own one, cut from the enemy's")
	t.check_eq(TeleportView.of(t)._teams[_world().pieces[Vector3(0, Y, 0)].id], 0, "and drawn in the new colour")
	await _use(Vector3(0, Y, 0))
	t.check(_is_on(Vector3(0, Y, 5)), "it takes you where it leads")
	await _stand(Vector3(1, Y, 0))
	p.request_lift_teleport.rpc_id(1, Vector3(0, Y, 0))
	t.check_eq(p.teleport_stock.size(), 1, "and is its own to pick up")
	p._server_clear_teleport_stock()
	return true


func test_what_ends_a_capture() -> bool:
	_field()
	var cell := Vector3(0, Y, 0)
	_put(TeleportPiece.CROSS, cell, ENEMY)
	_put(TeleportPiece.CROSS, Vector3(4, Y, 0))
	var p := t.player
	p.movement.keys.scripted = true
	await _stand(Vector3(4, Y, 1))
	p.movement.keys.held_keys[PlayerInput.CAPTURE_KEY] = true
	await _frames(5)
	t.check_eq(p.capture_cell, TeleportPiece.NOWHERE, "your own is not captured")
	for how: String in ["letting go", "walking off", "a stun", "a pick-up"]:
		p.movement.keys.held_keys[PlayerInput.CAPTURE_KEY] = true
		await _stand(Vector3(1, Y, 1))
		await _frames(20)
		t.check(p.capture_cell == cell and p.capture_time > 0.1, "capturing before %s" % how)
		match how:
			"letting go":
				p.movement.keys.held_keys.clear()
				await _frames(3)
			"walking off":
				await _stand(Vector3(3, Y, 0))
			"a stun":
				p.set_stunned(0.1, false)
				await _frames(3)
			"a pick-up":
				_world().lift(cell)
				await _frames(3)
		t.check(p.capture_cell == TeleportPiece.NOWHERE and p.capture_time == 0.0, "%s ends it" % how)
		p.stun_left = 0.0
	return true


func test_the_capture_key() -> bool:
	_field()
	_put(TeleportPiece.ZONE, Vector3(0, Y, 0), ENEMY)
	var ring := t.player.player_hud.capture_ring
	await _stand(Vector3(4, Y, 0))
	ring.update(t.player, 1.0)
	t.check(not ring.visible, "nothing shows away from one")
	await _stand(Vector3(1, Y, 0))
	ring.update(t.player, 1.0)
	t.check(ring.visible, "the key shows beside one")
	t.check(Keybinds.ACTIONS.has(PlayerInput.CAPTURE_KEY), "and can be changed in the menu")
	return true


func _press_key(code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.pressed = true
	t.player.player_input.handle(event)


func _press_button(button: MouseButton) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = true
	t.player.player_input.handle(event)
