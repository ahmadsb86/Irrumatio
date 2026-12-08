class_name HealthTests
extends RefCounted

## Health, damage scaling, slams and respawn (PlayerHealth + player.gd's server
## code). Run by tests/test_runner.gd. The test player "1" is also the server.

const TESTS: Array[String] = [
	"test_knockback_grows_as_health_drops",
	"test_slam_damage_falls_off_linearly",
	"test_five_hits_kill_and_respawn",
	"test_slam_scores_once_after_a_hit",
	"test_slam_needs_a_recent_hit_and_a_near_piece",
	"test_knocked_into_a_wall_reports_a_slam",
	"test_dead_player_disappears_for_others",
]

const STAND_Y := -0.6

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func test_knockback_grows_as_health_drops() -> bool:
	t.check(is_equal_approx(PlayerHealth.knockback_multiplier(PlayerHealth.MAX_HEALTH), 1.0), "1x at full health")
	t.check(is_equal_approx(PlayerHealth.knockback_multiplier(PlayerHealth.MAX_HEALTH * 0.5), 1.5), "1.5x at half")
	t.check(is_equal_approx(PlayerHealth.knockback_multiplier(0.0), 2.0), "2x at zero")
	return true


func test_slam_damage_falls_off_linearly() -> bool:
	var full := PlayerHealth.SLAM_MAX_DAMAGE
	var falloff := PlayerHealth.SLAM_FALLOFF_DISTANCE
	t.check(is_equal_approx(PlayerHealth.slam_damage(0.0), full), "full slam damage right next to the build")
	t.check(is_equal_approx(PlayerHealth.slam_damage(falloff * 0.5), full * 0.5), "half at half the distance")
	t.check(is_equal_approx(PlayerHealth.slam_damage(falloff + 1.0), 0.0), "none past the falloff")
	return true


func test_five_hits_kill_and_respawn() -> bool:
	var other := await _opponent()
	var pushes: Array[float] = []
	for i in 4:
		other.velocity = Vector3.ZERO
		t.player.perform_attack_attempt()
		pushes.append(other.velocity.length())
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH - 4 * PlayerHealth.HIT_DAMAGE), "4 hits")
	t.check(pushes[3] > pushes[0] * 1.3, "knockback grows as health drops")
	t.player.perform_attack_attempt()
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH), "the 5th hit kills: back to full")
	t.check(other.respawn_pending, "the killed player waits out the respawn countdown")
	other.global_position = Vector3(5, 3, 5)
	await t._physics_frames(ceili((PlayerHealth.RESPAWN_DELAY + 0.3) * Engine.physics_ticks_per_second))
	t.check(other.global_position.is_equal_approx(SeedLayout.spawn_position(2)), "killed player respawns")
	other.free()
	return true


func test_slam_scores_once_after_a_hit() -> bool:
	var cell := Vector3(0, -1, -1)  # seed floor next to the player's own
	t.player.health.start_knockback(t.player.global_position)
	t.player.report_slam.rpc_id(1, cell)
	var after_slam := t.player.health.current
	t.check(after_slam < PlayerHealth.MAX_HEALTH, "a slam after a hit deals damage")
	t.player.report_slam.rpc_id(1, cell)
	t.check(is_equal_approx(t.player.health.current, after_slam), "only one slam per hit")
	return true


func test_slam_needs_a_recent_hit_and_a_near_piece() -> bool:
	t.player.report_slam.rpc_id(1, Vector3(0, -1, -1))
	t.check(is_equal_approx(t.player.health.current, PlayerHealth.MAX_HEALTH), "no slam without a hit")
	t.player.health.start_knockback(t.player.global_position)
	t.player.report_slam.rpc_id(1, Vector3(0, -1, -20))
	t.check(is_equal_approx(t.player.health.current, PlayerHealth.MAX_HEALTH), "no slam into a missing piece")
	return true


# A ramp beside the player shows a vertical side; a backwards push hits it,
# the owner reports the slam and the server scores it (the test peer is both).
func test_knocked_into_a_wall_reports_a_slam() -> bool:
	BuildWorld.of(t).add_piece(Vector3(0, 0, 1), BuildWorld.ramp_type(Vector3(1, 0, 0)))
	t.player.rotation.y = 0.0
	t.player.health.start_knockback(t.player.global_position)  # as the server does on a hit
	DebugKnockback.apply(t.player)
	for i in 60:
		await t.physics_frame
	t.check(t.player.health.current < PlayerHealth.MAX_HEALTH, "slamming into the ramp's side deals damage")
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
	other._tick_remote_respawn(PlayerHealth.RESPAWN_DELAY + 0.1)
	t.check(not other.body_mesh.visible, "stays hidden until it is back at spawn")
	other.sync_position = SeedLayout.spawn_position(2)
	other._tick_remote_respawn(0.02)
	t.check(other.body_mesh.visible, "shows again at its spawn")
	t.check(other.collision_layer == layer, "with its collision back")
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
