class_name CombatTests
extends RefCounted

## Bat hits: the centre-screen hit area (MeleeHitArea), knockback reaching the
## hit player, and a player hit never breaking a build. Run by tests/test_runner.gd.
## The test player "1" stands on floor (0, -1, 0) facing -Z (see _reset_world).

const TESTS: Array[String] = [
	"test_hit_target_in_front",
	"test_hit_area_is_wider_than_a_ray",
	"test_no_hit_outside_the_box",
	"test_no_hit_out_of_range",
	"test_no_hit_through_a_piece",
	"test_no_hit_behind_you",
	"test_server_rejects_hit_behind_the_attacker",
	"test_hitting_a_player_knocks_back_and_keeps_builds",
	"test_break_reaches_past_the_build_ray",
	"test_knockback_holds_fov_until_landing",
	"test_mouse_look_turns_the_player",
]

const STAND_Y := -0.6  # a player's origin height when standing on a y = -1 floor

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


# A second player, not driven by any peer: it only stands where it is put.
func _opponent(pos: Vector3) -> Player:
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	other.set_physics_process(false)
	other.global_position = pos
	return other


func _aim(pitch: float, yaw: float = 0.0) -> void:
	t.player.rotation.y = yaw
	t.player.camera.rotation.x = pitch
	for i in 2:
		await t.physics_frame
	t.player.build_ray.force_raycast_update()


func test_hit_target_in_front() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, -1.2))
	await _aim(0.0)
	t.check(MeleeHitArea.find_target(t.player) == other, "opponent straight ahead is hit")
	other.free()
	return true


func test_hit_area_is_wider_than_a_ray() -> bool:
	# 0.4 m to the side: a crosshair ray would pass beside the body, the area still catches it.
	var other := _opponent(Vector3(0.4, STAND_Y, -1.2))
	await _aim(0.0)
	t.check(MeleeHitArea.find_target(t.player) == other, "opponent a bit off-centre is hit")
	other.free()
	return true


func test_no_hit_outside_the_box() -> bool:
	var other := _opponent(Vector3(1.0, STAND_Y, -1.0))
	await _aim(0.0)
	t.check(MeleeHitArea.find_target(t.player) == null, "opponent far to the side is missed")
	other.free()
	return true


func test_no_hit_out_of_range() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, -(MeleeHitArea.RANGE + 1.0)))
	await _aim(0.0)
	t.check(MeleeHitArea.find_target(t.player) == null, "opponent beyond range is missed")
	other.free()
	return true


func test_no_hit_through_a_piece() -> bool:
	# Under the seed floor ahead (0, -1, -1), looking down at that floor.
	var other := _opponent(Vector3(0, -1.5, -1.0))
	await _aim(-0.9)
	t.check(MeleeHitArea.find_target(t.player) == null, "opponent hidden under a floor is missed")
	other.free()
	return true


# Facing away from an opponent never hits them, however close they stand.
func test_no_hit_behind_you() -> bool:
	for z: float in [0.3, 0.6, 1.5]:
		var other := _opponent(Vector3(0, STAND_Y, z))
		await _aim(0.0)
		t.check(MeleeHitArea.find_target(t.player) == null, "opponent %.1f m behind is missed" % z)
		other.free()
	return true


# A client that claims a hit on a player behind it is refused by the server,
# even when the request itself looks fine.
func test_server_rejects_hit_behind_the_attacker() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, 1.0))  # behind: the player faces -Z
	other.synchronizer.set_multiplayer_authority(1)
	await _aim(0.0)
	t.player.handle_hit.rpc_id(1, other.get_path(), Vector3(0, 1, 5), false)
	t.check(other.movement.knockback_timer == 0.0, "no knockback for a target behind")
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH), "no damage for a target behind")
	other.global_position = Vector3(0, STAND_Y, -1.0)  # now in front
	await _aim(0.0)
	t.player.handle_hit.rpc_id(1, other.get_path(), Vector3(0, 1, -5), false)
	t.check(other.movement.knockback_timer > 0.0, "a target in front is still hit")
	other.free()
	return true


func test_hitting_a_player_knocks_back_and_keeps_builds() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, -0.7))
	# Let this test's single peer (1) own the opponent, so the knockback RPC reaches it.
	other.synchronizer.set_multiplayer_authority(1)
	await _aim(-0.8)
	t.check(t.player.build_ray.is_colliding(), "the bat is also aimed at a piece")
	var piece_cell: Variant = BuildWorld.piece_cell(t.player.build_ray.get_collider())
	t.player.perform_attack_attempt(false)
	t.check(other.movement.knockback_timer > 0.0, "hit player is knocked back")
	t.check(other.velocity.length() > 1.0, "knockback changes the hit player's velocity")
	t.check(piece_cell != null and BuildWorld.of(t).has_piece(piece_cell), "the piece behind is not broken")
	other.free()
	return true


# Breaking builds reaches further than the build ray, without changing the
# reach of player hits (MeleeHitArea.RANGE).
func test_break_reaches_past_the_build_ray() -> bool:
	t.check(MeleeHitArea.BREAK_RANGE > absf(t.player.build_ray.target_position.z), "break range is the longer one")
	var found := false
	# Facing +X, the arena's ramp rises away from the floor ahead.
	for i in 40:
		await _aim(0.2 - i * 0.02, -PI / 2.0)
		if not t.player.build_ray.is_colliding() and MeleeHitArea.find_piece_cell(t.player) != null:
			found = true
			break
	t.check(found, "a swing breaks a piece the build ray can't reach")
	var other := _opponent(Vector3(0, STAND_Y, -(MeleeHitArea.RANGE + 1.0)))
	await _aim(0.0)
	t.check(MeleeHitArea.find_target(t.player) == null, "player hits keep their old range")
	other.free()
	return true


# The debug K push throws the player backwards; while knocked back the FOV
# doesn't change (the vignette shows instead), and landing ends it.
func test_knockback_holds_fov_until_landing() -> bool:
	await _aim(0.0)
	var fov := t.player.camera.fov
	DebugKnockback.apply(t.player)
	t.check(t.player.velocity.z > 1.0, "pushed backwards, away from the front")
	t.check(t.player.movement.knocked_back, "knocked back after the push")
	for i in 20:
		await t.physics_frame
	t.check(not t.player.movement.on_floor(), "in the air from the push")
	t.check(is_equal_approx(t.player.camera.fov, fov), "FOV unchanged while knocked back")
	for i in 400 + ceili(PlayerHealth.RESPAWN_DELAY * Engine.physics_ticks_per_second):  # may fall off and respawn
		await t.physics_frame
		if not t.player.movement.knocked_back:
			break
	t.check(not t.player.movement.knocked_back, "landing ends the knockback")
	return true


# PlayerInput (split out of player.gd): mouse motion turns the body and pitches
# the camera while the mouse is captured.
func test_mouse_look_turns_the_player() -> bool:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		t.check(true, "mouse can't be captured here: skipped")
		return true
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(100, 50)
	t.player.player_input.handle(motion)
	t.check(t.player.rotation.y < -0.1, "moving the mouse right turns right")
	t.check(t.player.camera.rotation.x < -0.05, "moving the mouse down looks down")
	return true
