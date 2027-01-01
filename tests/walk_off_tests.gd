class_name WalkOffTests
extends RefCounted

## Falling off the arena (WalkOff): back where one stood after walking off, to the spawn
## after an enemy's hit. Run by tests/test_runner.gd.

const TESTS: Array[String] = [
	"test_walking_off_leads_back_and_changes_nothing",
	"test_walking_off_gives_the_bat_and_what_was_bought",
	"test_an_enemy_hit_leads_to_the_spawn",
	"test_standing_again_ends_the_hit",
	"test_an_own_impulse_is_walking_off",
	"test_a_broken_piece_leads_to_the_nearest_one",
	"test_the_piece_most_under_the_middle_counts",
	"test_a_teleport_counts_as_standing_there",
]

const FEET := GridBody.FEET_BELOW_ORIGIN
const HERE := Vector3(4, 0, 0)
const BESIDE := Vector3(5, 0, 0)
const FAR := Vector3(9, 0, 0)

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# The player standing on HERE, with a piece beside it and one further off.
func _stand(at := HERE + Vector3.UP * FEET) -> WalkOff:
	t.player.movement.keys.scripted = true
	BuildWorld.of(t).apply_snapshot({HERE: "floor", BESIDE: "floor", FAR: "floor"})
	t.player.global_position = at
	t.player.velocity = Vector3.ZERO
	t.player.movement.grid.on_floor = false
	await t._physics_frames(10)
	return t.player.movement.walk_off


# Drops it below the arena, as a fall does, and gives the server time to answer.
func _fall() -> void:
	t.player.global_position = Vector3(6, PlayerMovement.RESPAWN_Y + 1.0, 3)
	t.player.velocity = Vector3(1, -17, 1)
	t.player.movement.grid.on_floor = false
	await t._physics_frames(15)


func _is_over(cell: Vector3) -> bool:
	var off := t.player.global_position - cell
	return Vector2(off.x, off.z).length() < 0.01 and off.y > 0.0 and off.y <= WalkOff.RETURN_HEIGHT + 0.01


func _is_at_spawn() -> bool:
	return _is_over(SeedLayout.spawn_cell(1) + Vector3.UP * (SeedLayout.SPAWN_HEIGHT - WalkOff.RETURN_HEIGHT))


func test_walking_off_leads_back_and_changes_nothing() -> bool:
	await _stand()
	t.player.health.current = 40.0
	t.player.rotation.y = 0.7
	var flag := SeedLayout.team_of(2)
	t.player.set_flag(flag, MatchState.Flag.CARRIED, 1, t.player.global_position, 0.0)
	await _fall()
	t.check(_is_over(HERE), "back over the piece it stood on (%s)" % t.player.global_position)
	t.check(Vector2(t.player.velocity.x, t.player.velocity.z).is_zero_approx(), "standing still")
	t.check(is_equal_approx(t.player.health.current, 40.0), "as hurt as before")
	t.check(is_equal_approx(t.player.rotation.y, 0.7), "looking the same way")
	t.check(not t.player.is_spawn_protected(), "without protection")
	t.check_eq(MatchState.of(t).flag_state[flag], MatchState.Flag.CARRIED, "it keeps the flag")
	return true


func test_walking_off_gives_the_bat_and_what_was_bought() -> bool:
	await _stand()
	var me := t.player
	me._apply_loadout(false, 1, 0, 1)
	me.pending = {HeldItems.SMOKE: 1, HeldItems.IMPULSE: 2, ShopRules.SLIDE: 2, TeleportPiece.ZONE: 1}
	await t._physics_frames(5)
	t.check(not me.has_bat and me.impulse_left == 0, "nothing just for standing there")
	await _fall()
	t.check(me.has_bat and me.held_items.has_bat, "the bat is back")
	t.check_eq([me.smoke_left, me.impulse_left, me.movement.slide.left], [2, 2, 3], "bought on top of what was left")
	t.check(me.pending.is_empty(), "and nothing waits any more")
	t.check(me.held_items.has(TeleportPiece.ZONE), "the teleporter too")
	await _fall()
	t.check_eq([me.smoke_left, me.impulse_left, me.movement.slide.left], [2, 2, 3], "a second fall gives nothing more")
	me._server_clear_teleport_stock()
	return true


func test_an_enemy_hit_leads_to_the_spawn() -> bool:
	await _stand()
	t.player.health.current = 40.0
	t.player.receive_knockback_rpc(Vector3(0, 3, 3))
	await _fall()
	await t.create_timer(PlayerHealth.RESPAWN_DELAY).timeout
	t.check(_is_at_spawn(), "at its spawn (%s)" % t.player.global_position)
	t.check(is_equal_approx(t.player.health.current, PlayerHealth.MAX_HEALTH), "with full health")
	t.check(not t.player.movement.walk_off.hit_off, "and that hit is over")
	return true


func test_standing_again_ends_the_hit() -> bool:
	var walk_off: WalkOff = await _stand()
	t.player.receive_knockback_rpc(Vector3(0, 1, 0))
	await t._physics_frames(5)
	t.check(walk_off.hit_off, "a push that hasn't let go yet counts, also on the ground")
	await t._physics_frames(ceili(PlayerMovement.KNOCKBACK_TIME * Engine.physics_ticks_per_second) + 5)
	t.check(not walk_off.hit_off, "standing after it ends it")
	await _fall()
	t.check(_is_over(HERE), "so this was walking off")
	return true


func test_an_own_impulse_is_walking_off() -> bool:
	var walk_off: WalkOff = await _stand()
	t.player.receive_knockback_rpc(Vector3(0, 3, 3))
	t.player._on_impulse_blast(t.player.global_position)
	t.check(not walk_off.hit_off, "one's own impulse is no hit")
	t.player.receive_knockback_rpc(Vector3(0, 3, 3))
	t.player.receive_knockback_rpc(Vector3(0, 3, 3))
	t.player._on_impulse_blast(t.player.global_position)
	t.check(walk_off.hit_off, "but it doesn't undo an enemy's")
	return true


func test_a_broken_piece_leads_to_the_nearest_one() -> bool:
	await _stand()
	BuildWorld.of(t).remove_piece(HERE)
	await _fall()
	t.check(_is_over(BESIDE), "no kill for breaking the floor: on the nearest piece (%s)" % t.player.global_position)
	return true


func test_the_piece_most_under_the_middle_counts() -> bool:
	var walk_off: WalkOff = await _stand(HERE + Vector3(0.45, FEET, 0))
	t.check_eq(walk_off.cell, HERE, "a foot over the next piece")
	await _stand(HERE + Vector3(0.55, FEET, 0))
	t.check_eq(walk_off.cell, BESIDE, "more on that one")
	return true


func test_a_teleport_counts_as_standing_there() -> bool:
	var walk_off: WalkOff = await _stand()
	t.player.teleport_step._go(HERE, FAR)
	t.check_eq(walk_off.cell, FAR, "the other end, even in the air")
	return true
