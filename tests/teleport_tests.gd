class_name TeleportTests
extends RefCounted

## Teleport pieces: the links (against the answers of the original 2D engine),
## the server's checks, and stepping through. Run by tests/test_runner.gd. The
## test player "1" is also the server and starts on floor (0, -1, 0) facing -Z.

const TESTS: Array[String] = [
	"test_links_match_the_original_game",
	"test_height_makes_no_difference",
	"test_server_checks_a_placement",
	"test_moving_a_piece",
	"test_only_the_owner_picks_up",
	"test_teleport_floor_cannot_be_broken_or_buried",
	"test_stepping_on_teleports_the_way_you_look",
	"test_coming_down_onto_a_piece",
	"test_no_bouncing_back",
	"test_hops_and_flight_carry_on",
	"test_enemy_pieces_do_nothing",
	"test_newer_enemy_link_cuts",
	"test_buying_teleports",
	"test_buttons_place_and_pick_up",
]
const CASES := "res://tests/teleport_cases.json"
const Y := -1.0
const STANDING := Vector3(0, GridBody.FEET_BELOW_ORIGIN, 0)
const ENEMY := 2

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# --- helpers -----------------------------------------------------------------


# A 13 x 13 field of floors the test player built, and a clean board.
func _field() -> void:
	var floors: Dictionary = {}
	var builders: Dictionary = {}
	for x in range(-6, 7):
		for z in range(-6, 7):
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
	TeleportRules.put_down(piece, cell, _world().next_stamp(), _world().all())
	_world().place(piece)
	return piece


func _frames(count: int) -> void:
	for i in count:
		await t.physics_frame


func _stand(cell: Vector3) -> void:
	t.player.velocity = Vector3.ZERO
	t.player.global_position = cell + STANDING
	await _frames(3)


func _is_on(cell: Vector3) -> bool:
	return TeleportRules.flat(t.player.global_position.round()) == TeleportRules.flat(cell)


func _keys(links: Array[TeleportLink]) -> Array:
	var out := links.map(func(link: TeleportLink) -> String: return link.key())
	out.sort()
	return out


# --- tests -------------------------------------------------------------------


func test_links_match_the_original_game() -> bool:
	var games: Array = JSON.parse_string(FileAccess.get_file_as_string(CASES))
	var wrong := 0
	var moves := 0
	for game: Array in games:
		var placed: Dictionary[int, TeleportPiece] = {}
		for move: Dictionary in game:
			moves += 1
			var id := int(move["id"] as float)
			if not placed.has(id):
				placed[id] = TeleportPiece.make(id, move["kind"] as String, 1 + int(move["team"] as float))
			var others: Array[TeleportPiece] = []
			for other_id in placed:
				if other_id != id:
					others.append(placed[other_id])
			others.sort_custom(func(x: TeleportPiece, y: TeleportPiece) -> bool: return x.id < y.id)
			var cell := Vector3(move["col"] as float, 0, move["row"] as float)
			TeleportRules.put_down(placed[id], cell, moves, others)
			others.append(placed[id])
			var links := TeleportRules.resolve(others)
			var live: Array[TeleportLink] = links["live"]
			var cut: Array[TeleportLink] = links["cut"]
			wrong += int(_keys(live) != move["live"] or _keys(cut) != move["cut"])
	t.check(moves > 1000, "enough moves to compare (%d)" % moves)
	t.check_eq(wrong, 0, "every move gives the same live and cut links as the 2D game")
	return true


func test_height_makes_no_difference() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.CROSS, Vector3(0, Y + 3, 5))
	t.check_eq(_world().live.size(), 1, "pieces on different levels link")
	_put(TeleportPiece.ZONE, Vector3(0, Y + 1, 3), ENEMY)
	t.check_eq(_world().live.size(), 0, "and one on a third level blocks them")
	return true


func test_server_checks_a_placement() -> bool:
	_field()
	await _stand(Vector3(0, Y, 0))
	var p := t.player
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, 0))
	t.check_eq(_world().pieces.size(), 0, "nothing in stock, nothing placed")
	p._server_stock_teleports({TeleportPiece.CROSS: 2})
	t.check_eq(p.held_items._teleport_counts[TeleportPiece.CROSS], 2, "the hand knows the stock")
	p.request_place_teleport.rpc_id(1, "nonsense", Vector3(1, Y, 0))
	p.request_place_teleport.rpc_id(1, TeleportPiece.ZONE, Vector3(1, Y, 0))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y + 1, 0))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(60, Y, 0))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(NAN, Y, 0))
	BuildWorld.of(t).owners[Vector3(1, Y, 1)] = ENEMY
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, 1))
	BuildWorld.of(t).owners.erase(Vector3(1, Y, 1))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, 1))
	BuildWorld.of(t).add_piece(Vector3(1, Y + 1, 0), BuildWorld.ramp_type(Vector3(1, 0, 0)), 1)
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, 0))
	t.check_eq(_world().pieces.size(), 0, "wrong kind, no floor, too far, not your floor, under a ramp: refused")
	p.set_stunned(0.5, false)
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(-1, Y, 0))
	t.check_eq(_world().pieces.size(), 0, "refused while stunned")
	p.stun_left = 0.0
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(-1, Y, 0))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(-1, Y, 0))
	t.check_eq(_world().pieces.size(), 1, "your own free floor takes one")
	t.check_eq(p.teleport_stock.size(), 1, "and it leaves the stock")
	BuildWorld.of(t).add_piece(Vector3(-1, Y + 2, 0), PlacementRules.FLOOR, 1)
	t.check(not _world().can_place(Vector3(-1, Y + 2, 0), 1, BuildWorld.of(t)), "nor one right above another")
	return true


func test_moving_a_piece() -> bool:
	_field()
	await _stand(Vector3(0, Y, 0))
	t.player._server_stock_teleports({TeleportPiece.ORTHO: 1})
	t.player.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, Vector3(1, Y, 0))
	var stamp := _world().pieces[Vector3(1, Y, 0)].stamp
	t.player.request_lift_teleport.rpc_id(1, Vector3(1, Y, 0))
	t.check(_world().pieces.is_empty() and t.player.teleport_stock.size() == 1, "picked up, back in stock")
	t.player.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, Vector3(1, Y, 0))
	t.check_eq(_world().pieces[Vector3(1, Y, 0)].stamp, stamp, "put back where it was, it is as old as before")
	t.player.request_lift_teleport.rpc_id(1, Vector3(1, Y, 0))
	t.player._server_equip()
	t.check_eq(t.player.teleport_stock.size(), 1, "a death keeps the stock")
	t.player.request_place_teleport.rpc_id(1, TeleportPiece.ORTHO, Vector3(0, Y, 1))
	t.check(_world().pieces[Vector3(0, Y, 1)].stamp > stamp, "moved, it is new")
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


func test_stepping_on_teleports_the_way_you_look() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.CROSS, Vector3(5, Y, 0))
	_put(TeleportPiece.CROSS, Vector3(0, Y, -5))
	for look: Array in [[0.3, Vector3(0, Y, -5)], [-PI * 0.4, Vector3(5, Y, 0)], [PI, Vector3(5, Y, 0)]]:
		t.player.rotation.y = look[0]
		await _stand(Vector3(2, Y, 2))
		await _stand(Vector3(0, Y, 0))
		if look[0] != PI:  # facing away from both, either will do
			t.check(_is_on(look[1] as Vector3), "facing %.1f goes to %s" % look)
		t.check(not _is_on(Vector3(0, Y, 0)), "it always goes somewhere")
	return true


func test_coming_down_onto_a_piece() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(-5, Y, 0))
	t.player.rotation.y = 0.0
	var movement := t.player.movement
	movement.keys.scripted = true
	var ledge := Vector3(0, Y + 1, 1)
	for type: String in [BuildWorld.ramp_type(Vector3(0, 0, 1)), PlacementRules.FLOOR]:
		BuildWorld.of(t).add_piece(ledge, type, 1)
		await _stand(ledge + Vector3(0, 0.2, 0))
		await _frames(30)
		movement.keys.held_keys[KEY_W] = true
		for i in 200:
			await t.physics_frame
			if t.player.global_position.z < 0.25:  # clear of the ledge
				break
		movement.keys.held_keys.clear()  # stop at once, still over the piece
		await _frames(60)
		t.check(t.player.global_position.x < -3.0, "down from %s it still goes through" % type)
		BuildWorld.of(t).remove_piece(ledge)
	return true


func test_no_bouncing_back() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(5, Y, 0))
	await _stand(Vector3(2, Y, 2))
	await _stand(Vector3(0, Y, 0))
	await _frames(60)
	t.check(_is_on(Vector3(5, Y, 0)), "it stays where it arrived")
	Input.action_press("ui_accept")
	await _frames(200)  # hopping on the spot is not stepping off
	Input.action_release("ui_accept")
	t.check(_is_on(Vector3(5, Y, 0)), "even while hopping on it")
	await _stand(Vector3(5, Y, 1))
	await _stand(Vector3(5, Y, 0))
	t.check(_is_on(Vector3(0, Y, 0)), "stepping off and on again goes back")
	return true


func test_hops_and_flight_carry_on() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, -1))
	_put(TeleportPiece.ORTHO, Vector3(-5, Y, -1))
	t.player.rotation.y = 0.0
	var movement := t.player.movement
	movement.keys.scripted = true
	await _stand(Vector3(0, Y, 1))
	movement.keys.held_keys[KEY_W] = true
	var before := 0.0
	for i in 200:
		before = t.player.velocity.length()
		await t.physics_frame
		if t.player.global_position.x < -3.0:
			break
	t.check(_is_on(Vector3(-5, Y, -1)), "walking on goes through")
	t.check(is_equal_approx(t.player.velocity.length(), before), "at the same speed (%.2f)" % before)
	# In flight at 5 m/s, landing right on the piece.
	movement.keys.held_keys.clear()
	await _stand(Vector3(0, Y, 1))
	movement.keys.held_keys[KEY_W] = true
	movement.keys.held_keys[KEY_SPACE] = true
	movement.keys.held_actions[&"ui_accept"] = true
	movement.bhop_count = 4
	movement.grid.on_floor = false
	t.player.global_position = Vector3(0, Y + 0.05, -0.55) + STANDING
	t.player.velocity = Vector3(0, -1.0, -AirMomentum.MAX_SPEED)
	movement.prev_h_speed = AirMomentum.MAX_SPEED
	movement.momentum.active = true
	for i in 20:
		await t.physics_frame
		if t.player.global_position.x < -3.0:
			break
	await _frames(3)
	t.check(t.player.global_position.x < -3.0, "landing on it goes through")
	var flat_speed := TeleportRules.flat(t.player.velocity).length()
	t.check(is_equal_approx(flat_speed, AirMomentum.MAX_SPEED), "the flight's speed is kept (%.2f)" % flat_speed)
	t.check(movement.momentum.active and movement.bhop_count == 5, "and the hop counts (%d)" % movement.bhop_count)
	t.check(t.player.velocity.y > 0.0, "already on the next hop")
	return true


func test_enemy_pieces_do_nothing() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 0), ENEMY)
	_put(TeleportPiece.ORTHO, Vector3(5, Y, 0), ENEMY)
	t.check_eq(_world().live.size(), 1, "the enemy's are linked")
	await _stand(Vector3(2, Y, 2))
	await _stand(Vector3(0, Y, 0))
	t.check(_is_on(Vector3(0, Y, 0)), "but take you nowhere")
	return true


func test_newer_enemy_link_cuts() -> bool:
	_field()
	_put(TeleportPiece.ORTHO, Vector3(-3, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(3, Y, 0))
	_put(TeleportPiece.ORTHO, Vector3(0, Y, -3), ENEMY)
	_put(TeleportPiece.ORTHO, Vector3(0, Y, 3), ENEMY)
	t.check(_world().live.size() == 1 and _world().live[0].team() == 1, "the newer link wins the crossing")
	t.check_eq(_world().cut.size(), 1, "the older one is cut")
	await _stand(Vector3(-3, Y, 2))
	await _stand(Vector3(-3, Y, 0))
	t.check(_is_on(Vector3(-3, Y, 0)), "a cut link takes you nowhere")
	t.check_eq(TeleportView.of(t).beams.size(), 2, "both show, one of them cut")
	_world().lift(Vector3(0, Y, 3))
	t.check_eq(_world().live.size(), 1, "it comes back when its cutter goes")
	t.check_eq(TeleportView.of(t).tiles.size(), 3, "and the lifted piece is gone from view")
	return true


func test_buying_teleports() -> bool:
	_field()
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
	await _stand(Vector3(0, Y, 0))
	p.request_place_teleport.rpc_id(1, TeleportPiece.CROSS, Vector3(1, Y, 0))
	p.request_buy.rpc_id(1, TeleportPiece.CROSS)
	p.request_buy.rpc_id(1, TeleportPiece.CROSS)
	t.check_eq(p.pending[TeleportPiece.CROSS], 1, "a placed one counts toward the limit")
	p._server_reset_wallet()
	t.check(p.teleport_stock.is_empty(), "a new match clears the stock")
	return true


func test_buttons_place_and_pick_up() -> bool:
	_field()
	await _stand(Vector3(0, Y, 0))
	var p := t.player
	p._server_stock_teleports({TeleportPiece.CROSS: 1, TeleportPiece.ZONE: 1})
	p.rotation.y = 0.0
	p.camera.rotation.x = -0.5  # at the floor ahead
	_press_key(HeldItems.KEYS[HeldItems.TELEPORT])
	t.check_eq(p.held_items.equipped, HeldItems.TELEPORT, "its key takes the teleports out")
	await _frames(3)
	var cell := Vector3(0, Y, -1)
	t.check_eq(p.teleport_aim.outline.shown_kind, "floor", "the floor aimed at is outlined")
	_press_button(MOUSE_BUTTON_LEFT)
	t.check(_world().has_piece(cell) and _world().pieces[cell].kind == TeleportPiece.CROSS, "left click places it")
	t.check_eq(p.held_items.teleport_kind, TeleportPiece.ZONE, "the next kind comes to hand")
	await _frames(2)
	_press_button(MOUSE_BUTTON_LEFT)
	t.check_eq(_world().pieces.size(), 1, "not on a taken floor")
	_press_button(MOUSE_BUTTON_RIGHT)
	t.check(not _world().has_piece(cell) and p.teleport_stock.size() == 2, "right click picks it up")
	_press_key(HeldItems.KEYS[HeldItems.TELEPORT])
	t.check_eq(p.held_items.teleport_kind, TeleportPiece.CROSS, "the key again changes kind")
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
