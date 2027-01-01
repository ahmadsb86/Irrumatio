class_name HealthTests
extends RefCounted

## Health, damage scaling, no slam damage and respawn (PlayerHealth + player.gd's server
## code). Run by tests/test_runner.gd. The test player "1" is also the server.

const TESTS: Array[String] = [
	"test_knockback_grows_as_health_drops",
	"test_three_hits_kill_and_respawn",
	"test_a_death_waits_with_the_shop_open",
	"test_a_capture_has_no_wait",
	"test_instant_respawn_does_not_cover_the_view_first",
	"test_no_hits_just_after_a_spawn",
	"test_hit_into_a_build_does_no_extra_damage",
	"test_old_slam_reports_score_nothing",
	"test_dead_player_disappears_for_others",
	"test_others_see_it_come_back_without_gliding",
]

const STAND_Y := -0.6

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_knockback_grows_as_health_drops() -> bool:
	t.check(is_equal_approx(PlayerHealth.knockback_multiplier(PlayerHealth.MAX_HEALTH), 1.2), "1.2x at full health")
	t.check(is_equal_approx(PlayerHealth.knockback_multiplier(PlayerHealth.MAX_HEALTH * 0.5), 1.6), "1.6x at half")
	t.check(is_equal_approx(PlayerHealth.knockback_multiplier(0.0), 2.0), "2x at zero")
	return true


func test_three_hits_kill_and_respawn() -> bool:
	var other := await _opponent()
	var pushes: Array[float] = []
	for i in 2:
		other.velocity = Vector3.ZERO
		t.player.perform_attack_attempt(false)
		pushes.append(other.velocity.length())
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH - 2 * PlayerHealth.HIT_DAMAGE), "2 hits")
	t.check(pushes[1] > pushes[0] * 1.2, "knockback grows as health drops")
	t.player.perform_attack_attempt(false)
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH), "the 3rd hit kills: back to full")
	t.check(other.respawn_pending, "nothing else happens to the killed player until it is back")
	other.global_position = Vector3(5, 3, 5)
	await t._physics_frames(ceili((PlayerHealth.respawn_delay + 0.3) * Engine.physics_ticks_per_second))
	t.check(other.global_position.is_equal_approx(SeedLayout.spawn_position(2)), "killed player respawns")
	other.free()
	return true


func test_a_death_waits_with_the_shop_open() -> bool:
	t.player.global_position = Vector3(5, 3, 5)
	t.player._server_respawn()
	t.check(is_equal_approx(t.player.movement.respawn_left, 2.0), "two seconds")
	await t._physics_frames(5)
	t.check(t.player.player_hud.shop.is_open(), "with the shop open")
	t.check(t.player.global_position.is_equal_approx(Vector3(5, 3, 5)), "frozen where it was")
	await t.create_timer(PlayerHealth.RESPAWN_DELAY).timeout
	t.check(not t.player.player_hud.shop.is_open(), "which closes at the spawn")
	var spawn := SeedLayout.spawn_position(1)
	t.check(t.player.global_position.distance_to(spawn) < 0.5, "at the spawn")
	t.check(t.player.spawn_protection_left > 0.0, "and still safe for a moment")
	return true


func test_a_capture_has_no_wait() -> bool:
	t.player.global_position = Vector3(5, 3, 5)
	t.player._server_capture(t.player)
	t.check(t.player.movement.respawn_left <= 0.0, "no countdown")
	await t._physics_frames(5)
	t.check(t.player.global_position.distance_to(SeedLayout.spawn_position(1)) < 0.5, "at the spawn at once")
	t.player.points = 0
	return true


func test_instant_respawn_does_not_cover_the_view_first() -> bool:
	PlayerHealth.respawn_delay = 0.0
	var wipe := DeathWipe.new()
	t.root.add_child(wipe)
	wipe.update(0.1, Vector3(0, PlayerMovement.RESPAWN_Y - 1.0, 0), false)
	t.check(not wipe._black.visible, "still falling: nothing covers the view yet")
	PlayerHealth.respawn_delay = PlayerHealth.RESPAWN_DELAY
	wipe.on_respawned()
	t.check_eq(wipe._state, DeathWipe.State.REVEALING, "back: black, and already sliding away")
	await t.create_timer(DeathWipe.REVEAL_TIME + 0.1).timeout
	t.check(not wipe._black.visible, "and gone")
	wipe.free()
	return true


# Half a second in which nothing hits a player who just spawned, counted from when the
# server sees it at its spawn.
func test_no_hits_just_after_a_spawn() -> bool:
	var other := await _opponent()
	var spawn := SeedLayout.spawn_position(2)
	var push := Vector3(0, 0, -MeleeHitArea.KNOCKBACK_STRENGTH)
	other._server_protect_spawn()
	other._server_tick_protection(0.2, spawn + Vector3(9, 0, 0))
	t.check(is_equal_approx(other.spawn_protection_left, 0.5), "it waits for the player to arrive")
	other._server_tick_protection(0.45, spawn)
	t.player._server_apply_hit(other, push, PlayerHealth.HIT_DAMAGE, true)
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH), "0.45 s in: no damage")
	t.check(other.velocity == Vector3.ZERO and not other.is_stunned(), "no push and no stun either")
	other._server_tick_protection(0.06, spawn)
	t.player._server_apply_hit(other, push, PlayerHealth.HIT_DAMAGE, false)
	t.check(other.health.current < PlayerHealth.MAX_HEALTH, "after 0.5 s it can be hit")
	other._server_protect_spawn()
	for i in 6:
		other._server_tick_protection(0.2, spawn + Vector3(9, 0, 0))
	t.check(not other.is_spawn_protected(), "staying away from the spawn doesn't keep it safe")
	other.free()
	return true


# Slam damage is gone: a hit whose knockback runs into a build does only the
# hit's own damage.
func test_hit_into_a_build_does_no_extra_damage() -> bool:
	var other := await _opponent()
	var world := BuildWorld.of(t)
	world.apply_snapshot(SeedLayout.line_pieces())  # open ground: only the old line under everyone
	var push := Vector3(0, 0.5, -1).normalized() * MeleeHitArea.KNOCKBACK_STRENGTH
	t.player._server_apply_hit(other, push, PlayerHealth.HIT_DAMAGE, false)
	var plain := PlayerHealth.MAX_HEALTH - PlayerHealth.HIT_DAMAGE
	t.check(is_equal_approx(other.health.current, plain), "nothing in the way: just the hit")
	world.add_piece(Vector3(0, 0, -2), BuildWorld.ramp_type(Vector3(0, 0, -1)))
	t.player._server_apply_hit(other, push, PlayerHealth.HIT_DAMAGE, false)
	var twice := plain - PlayerHealth.HIT_DAMAGE
	t.check(is_equal_approx(other.health.current, twice), "a build in the way: still just the hit")
	other.free()
	return true


func test_old_slam_reports_score_nothing() -> bool:
	t.player.report_slam.rpc_id(1, Vector3(0, -1, -1))
	t.check(is_equal_approx(t.player.health.current, PlayerHealth.MAX_HEALTH), "a client's slam report is ignored")
	return true


# On a peer that doesn't own a player, its respawn countdown hides the body and
# its collision; it shows again once it is synced back at its spawn.
func test_dead_player_disappears_for_others() -> bool:
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"  # owned by peer 2, not this test's peer
	t.root.add_child(other)
	other.set_physics_process(false)
	var layer := other.collision_layer
	other.respawn_countdown(PlayerHealth.RESPAWN_DELAY)
	t.check(not other.body_mesh.visible, "the dead player's body is hidden")
	t.check(other.collision_layer == 0, "and can't be bumped into or hit")
	t.check(is_equal_approx(other.movement.respawn_left, 0.0), "only its owner freezes and counts down")
	other.sync_position = Vector3(5, 3, 5)  # still where it died
	other.presence.tick(PlayerHealth.RESPAWN_DELAY + 0.1)
	t.check(not other.body_mesh.visible, "stays hidden until it is back at spawn")
	other.sync_position = SeedLayout.spawn_position(2)
	other.presence.tick(0.02)
	t.check(other.body_mesh.visible, "shows again at its spawn")
	t.check(other.collision_layer == layer, "with its collision back")
	other.free()
	return true


func test_others_see_it_come_back_without_gliding() -> bool:
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"  # owned by peer 2, not this test's peer
	t.root.add_child(other)
	other.set_physics_process(false)
	other.global_position = Vector3(5, 3, 5)
	other.sync_position = other.global_position
	other.respawn_countdown(0.0)
	other.sync_position = SeedLayout.spawn_position(2)
	other.animation.update_remote(0.02)
	other.presence.tick(0.02)
	t.check(other.body_mesh.visible, "shown as soon as it is back")
	t.check(other.global_position.distance_to(other.sync_position) < 0.1, "standing at its spawn, not on the way")
	other.free()
	return true


func _opponent() -> Player:
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	other.set_physics_process(false)
	other.global_position = Vector3(0, STAND_Y, -0.7)
	other.synchronizer.set_multiplayer_authority(1)  # this test's peer owns it, so its RPCs arrive
	t.player.rotation.y = 0.0
	t.player.camera.rotation.x = -0.8
	for i in 2:
		await t.physics_frame  # let the physics space see the new body
	return other
