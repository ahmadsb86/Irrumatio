class_name HealthTests
extends RefCounted

## Health, damage scaling, slams and respawn (PlayerHealth + player.gd's server
## code). Run by tests/test_runner.gd. The test player "1" is also the server.

const TESTS: Array[String] = [
	"test_knockback_grows_as_health_drops",
	"test_slam_rays_see_pieces_not_the_floor_below",
	"test_five_hits_kill_and_respawn",
	"test_hit_into_a_build_slams",
	"test_old_slam_reports_score_nothing",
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


# SlamRule's ray maths, on the same cases as sim/rays.py's piece_hit.
func test_slam_rays_see_pieces_not_the_floor_below() -> bool:
	var floor_type := PlacementRules.FLOOR
	var ahead := SlamRule.piece_ray(floor_type, Vector3(0, 0, -2), Vector3(0, -0.05, 0), Vector3(0, 0, -1))
	t.check(is_equal_approx(ahead, 1.5), "a floor slab level with the ray is hit at its near edge")
	var below := SlamRule.piece_ray(floor_type, Vector3(0, -1, 0), Vector3(0, -0.6, 0), Vector3(0, 0, -1))
	t.check(below == INF, "the floor under the player is not in the way")
	var ramp := BuildWorld.ramp_type(Vector3(0, 0, -1))  # rises toward -z
	var slope := SlamRule.piece_ray(ramp, Vector3(0, 0, -2), Vector3(0, -0.6, -0.7), Vector3(0, 0, -1))
	t.check(is_equal_approx(slope, 1.2), "a ramp's slope ahead is hit")
	var push := Vector3(0, 3, -6)
	t.check(SlamRule.slams(Vector3(0, -0.6, -0.7), push, {Vector3(0, 0, -2): ramp}), "pushed into the ramp: a slam")
	t.check(not SlamRule.slams(Vector3(0, -0.6, -0.7), -push, {Vector3(0, 0, -2): ramp}), "pushed away: none")
	t.check(
		not SlamRule.slams(Vector3(0, -0.6, -0.7), Vector3(0, 7, 0), {Vector3(0, 0, -2): ramp}), "straight up: none"
	)
	return true


func test_five_hits_kill_and_respawn() -> bool:
	var other := await _opponent()
	var pushes: Array[float] = []
	for i in 4:
		other.velocity = Vector3.ZERO
		t.player.perform_attack_attempt(false)
		pushes.append(other.velocity.length())
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH - 4 * PlayerHealth.HIT_DAMAGE), "4 hits")
	t.check(pushes[3] > pushes[0] * 1.3, "knockback grows as health drops")
	t.player.perform_attack_attempt(false)
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH), "the 5th hit kills: back to full")
	t.check(other.respawn_pending, "the killed player waits out the respawn countdown")
	other.global_position = Vector3(5, 3, 5)
	await t._physics_frames(ceili((PlayerHealth.RESPAWN_DELAY + 0.3) * Engine.physics_ticks_per_second))
	t.check(other.global_position.is_equal_approx(SeedLayout.spawn_position(2)), "killed player respawns")
	other.free()
	return true


# The server scores a slam when the hit lands: a build in the knockback's path
# adds SlamRule.SLAM_DAMAGE, exactly once, and nothing else does.
func test_hit_into_a_build_slams() -> bool:
	var other := await _opponent()
	var world := BuildWorld.of(t)
	world.apply_snapshot(SeedLayout.pieces())  # open ground: only the line under everyone
	var push := Vector3(0, 0.5, -1).normalized() * MeleeHitArea.KNOCKBACK_STRENGTH
	t.player._server_apply_hit(other, push, PlayerHealth.HIT_DAMAGE, false)
	var plain := PlayerHealth.MAX_HEALTH - PlayerHealth.HIT_DAMAGE
	t.check(is_equal_approx(other.health.current, plain), "nothing in the way: just the hit")
	world.add_piece(Vector3(0, 0, -2), BuildWorld.ramp_type(Vector3(0, 0, -1)))
	t.player._server_apply_hit(other, push, PlayerHealth.HIT_DAMAGE, false)
	var slammed := plain - PlayerHealth.HIT_DAMAGE - SlamRule.SLAM_DAMAGE
	t.check(is_equal_approx(other.health.current, slammed), "a build in the way: hit + slam")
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
