class_name ImpulseTests
extends RefCounted

## The impulse grenade (ImpulseThrow, its RPCs, the blast) and a thrown bat
## counting as a light hit on builds. Run by tests/test_runner.gd. The test
## player "1" is also the server and stands on floor (0, -1, 0) facing -Z.

const TESTS: Array[String] = [
	"test_push_reaches_one_metre",
	"test_server_checks_an_impulse_throw",
	"test_blast_pushes_players_in_reach_without_damage",
	"test_click_hold_throws_impulse",
	"test_respawn_refills_impulse",
	"test_thrown_bat_hits_a_build_like_a_light_swing",
	"test_impulse_speed_lasts_in_the_air",
	"test_impulse_speed_lasts_through_hops_until_walking",
	"test_own_impulse_underfoot_boosts_the_run",
	"test_impulse_top_speed",
	"test_impulse_speed_can_be_steered",
	"test_sharp_steering_keeps_flight_and_streak_together",
	"test_impulse_widens_the_view_smoothly",
	"test_bat_hit_does_not_keep_its_speed",
]

const STAND_Y := -0.6
## Looking down at the floor 2 m ahead (radians).
const BAT_PITCH := -0.25

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func _opponent(pos: Vector3) -> Player:
	var other := t.PLAYER_SCENE.instantiate() as Player
	other.name = "2"
	t.root.add_child(other)
	other.set_physics_process(false)
	other.global_position = pos
	other.synchronizer.set_multiplayer_authority(1)  # this test's peer owns it, so its RPCs arrive
	return other


func _aim(pitch: float) -> void:
	t.player.rotation.y = 0.0
	t.player.camera.rotation.x = pitch
	for i in 2:
		await t.physics_frame


func _thrown() -> ThrownSmoke:
	return t.player.get_node_or_null("ThrownImpulse") as ThrownSmoke


func test_push_reaches_one_metre() -> bool:
	var blast := Vector3(0, -1, 0)
	t.check(ImpulseThrow.push_for(blast, Vector3(0, -1, -1.2)) == Vector3.ZERO, "out of reach: no push")
	var push := ImpulseThrow.push_for(blast, Vector3(0, -0.6, -0.8))
	t.check(is_equal_approx(push.length(), ImpulseThrow.STRENGTH), "in reach: full strength")
	t.check(push.z < 0.0 and push.y > 0.0, "away from the blast, and up")
	t.check(
		ImpulseThrow.push_for(blast, blast + Vector3.UP * 0.3).normalized().is_equal_approx(Vector3.UP), "on top: up"
	)
	var launch := ImpulseThrow.launch_velocity(Vector3.FORWARD, 1.0)
	t.check(launch.is_equal_approx(SmokeThrow.launch_velocity(Vector3.FORWARD, 1.0)), "thrown as hard as the smoke")
	return true


func test_server_checks_an_impulse_throw() -> bool:
	await _aim(0.0)
	var eye := t.player.camera.global_position
	t.player.request_impulse.rpc_id(1, eye, Vector3.BACK, 1.0)
	t.check(_thrown() == null and t.player.impulse_left == ImpulseThrow.PER_LIFE, "a throw backwards is refused")
	t.player.set_stunned(0.5, true)
	t.player.request_impulse.rpc_id(1, eye, Vector3.FORWARD, 1.0)
	t.check(_thrown() == null, "refused in a heavy stun")
	t.player.stun_left = 0.0
	for i in ImpulseThrow.PER_LIFE:
		t.player.request_impulse.rpc_id(1, eye, Vector3.FORWARD, 1.0)
	t.check(t.player.impulse_left == 0 and t.player.held_items.impulse_left == 0, "every impulse used")
	var last := _thrown()
	t.player.request_impulse.rpc_id(1, eye, Vector3.FORWARD, 1.0)
	t.check(_thrown() == last, "none left: refused")
	return true


# Thrown at the floor between the thrower and an opponent 0.8 m ahead: both
# are within a metre of where it lands, so both fly, and nobody is hurt.
func test_blast_pushes_players_in_reach_without_damage() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, -0.8))
	await _aim(-1.35)
	t.player._throw_impulse(0.0)
	for i in 60:
		await t.physics_frame
		if other.movement.knockback_timer > 0.0:
			break
	t.check(other.movement.knockback_timer > 0.0, "the opponent is blasted")
	t.check(other.velocity.z < -1.0 and other.velocity.y > 1.0, "away from the blast, and up")
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH), "no damage")
	t.check(not other.is_stunned(), "no stun")
	t.check(_thrown() == null, "the grenade is gone once it goes off")
	other.free()
	return true


func test_click_hold_throws_impulse() -> bool:
	await _aim(0.0)
	var key := InputEventKey.new()
	key.keycode = KEY_Q
	key.pressed = true
	t.player.player_input.handle(key)
	t.check(t.player.held_items.equipped == HeldItems.IMPULSE, "Q takes out the impulse grenade")
	var click := InputEventAction.new()
	click.action = &"attack"
	click.pressed = true
	t.player.player_input.handle(click)
	t.player.player_input.tick(0.3)
	t.check(t.player.player_input.charge() > 0.0, "holding the attack button charges it")
	var release := InputEventAction.new()
	release.action = &"attack"
	release.pressed = false
	t.player.player_input.handle(release)
	t.check(_thrown() != null, "releasing it throws")
	return true


func test_respawn_refills_impulse() -> bool:
	await _aim(0.0)
	t.player._throw_impulse(1.0)
	t.check(t.player.impulse_left == ImpulseThrow.PER_LIFE - 1, "one used")
	t.player._server_equip()
	t.check(t.player.held_items.impulse_left == ImpulseThrow.PER_LIFE, "the owner's count is full after a respawn")
	t.player.impulse_left = 0
	t.player._server_equip()
	t.check(t.player.impulse_left == ImpulseThrow.PER_LIFE, "the server's count is full again")
	return true


# A floor built 2 m in front of the thrower takes a light hit from
# a thrown bat: first damaged, then broken by a second throw.
func test_thrown_bat_hits_a_build_like_a_light_swing() -> bool:
	var world := BuildWorld.of(t.player.get_tree())
	# One beside the spawn: straight ahead of it are flag floors, which never break.
	var cell := Vector3(1, -1, -2)
	world.add_piece(cell, PlacementRules.FLOOR)
	world.add_piece(Vector3(1, -1, 0), PlacementRules.FLOOR)
	t.player.global_position.x = 1.0
	await _aim(BAT_PITCH)
	t.player._throw_bat(1.0)
	for i in 60:
		await t.physics_frame
	t.check(world.has_piece(cell) and world.is_damaged(cell), "one thrown bat damages it")
	t.player.has_bat = true  # the bat back, as after a respawn
	t.player.held_items.set_has_bat(true)
	await _aim(BAT_PITCH)
	t.player._throw_bat(1.0)
	for i in 60:
		await t.physics_frame
	t.check(not world.has_piece(cell), "a second one breaks it")
	return true


# A long, wide field of floors to fly over, the player pushed along -Z.
func _push_over_field(push: Vector3) -> void:
	var field: Dictionary = {}
	for z in 60:
		for x in range(-4, 5):
			field[Vector3(x, -1, -z)] = PlacementRules.FLOOR
	BuildWorld.of(t).apply_snapshot(field)
	await _aim(0.0)
	t.player.receive_knockback_rpc(push)


func _flat_speed() -> float:
	return Vector2(t.player.velocity.x, t.player.velocity.z).length()


func test_impulse_speed_lasts_in_the_air() -> bool:
	await _push_over_field(Vector3(0, 12, -9))  # high enough to outlast the old 0.35 s
	t.player.impulse_blast(t.player.global_position + Vector3(0, 0, 0.5))
	t.check(t.player.movement.momentum.active, "a blast's push is kept")
	for i in 200:
		await t.physics_frame
	t.check(not t.player.movement.on_floor(), "still flying after 1.2 s")
	t.check(is_equal_approx(_flat_speed(), AirMomentum.MAX_SPEED), "at the capped speed (%.2f)" % _flat_speed())
	await _push_over_field(Vector3.ZERO)
	t.player.global_position = Vector3(0, -0.6, 0)
	for i in 60:
		await t.physics_frame
	Input.action_press("ui_accept")
	t.player.receive_knockback_rpc(Vector3(0, 6, -9))
	await t.physics_frame
	await t.physics_frame
	Input.action_release("ui_accept")
	t.check(t.player.velocity.y > 5.5, "jumping as it hits doesn't shrink the lift (%.2f)" % t.player.velocity.y)
	return true


func test_impulse_speed_lasts_through_hops_until_walking() -> bool:
	await _push_over_field(Vector3(0, 5, -9))
	Input.action_press("ui_accept")  # holding jump: hop on every landing
	t.player.impulse_blast(t.player.global_position + Vector3(0, 0, 0.5))
	var landings := 0
	for i in 400:
		await t.physics_frame
		landings += int(t.player.movement.on_floor())
	t.check(landings >= 3, "several hops (%d)" % landings)
	t.check(is_equal_approx(_flat_speed(), AirMomentum.MAX_SPEED), "hopping keeps it all (%.2f)" % _flat_speed())
	Input.action_release("ui_accept")
	for i in 200:
		await t.physics_frame
		if t.player.movement.on_floor():
			break
	for i in 30:  # 0.18 s: the hop window, then a few ticks to stop
		await t.physics_frame
	t.check(_flat_speed() < PlayerMovement.SPEED, "staying on the ground drops it at once (%.2f)" % _flat_speed())
	t.check(not t.player.movement.momentum.active, "and it is over")
	return true


func test_own_impulse_underfoot_boosts_the_run() -> bool:
	await _push_over_field(Vector3.ZERO)
	var keys := t.player.movement.keys
	keys.scripted = true
	keys.held_keys[KEY_W] = true
	keys.held_actions["ui_accept"] = true
	for ahead: bool in [true, false]:
		t.player.global_position = Vector3(0, -0.6, 0)
		t.player.movement.momentum.stop()
		for i in 10:
			await t.physics_frame
		var blast := t.player.global_position + Vector3(0, -0.3, -0.2 if ahead else 0.2)
		t.player.receive_knockback_rpc(ImpulseThrow.push_for(blast, t.player.global_position))
		t.player.impulse_blast(blast)
		var slowest := INF
		for i in 150:
			await t.physics_frame
			slowest = minf(slowest, _flat_speed())
		t.check(t.player.velocity.z < 0.0, "carried on the way it ran")
		t.check(slowest >= AirMomentum.MIN_SPEED, "at speed all the way (slowest %.2f)" % slowest)
	return true


# Best case 4.3 m/s (Haiqa, 2026-12-29), and still faster than the longest bunny hop,
# or the flight would end the moment it starts.
func test_impulse_top_speed() -> bool:
	var fastest_hop := PlayerMovement.SPEED + PlayerMovement.BHOP_MAX_HOPS * PlayerMovement.BHOP_BOOST_PER_HOP
	t.check(is_equal_approx(AirMomentum.MAX_SPEED, 4.3), "4.3 at the most")
	t.check(AirMomentum.MIN_SPEED > fastest_hop, "the slowest flight beats the fastest hop")
	t.check(PlayerMovement.AIR_CONTROL < PlayerMovement.GROUND_CONTROL, "the air steers less than the ground")
	return true


func test_impulse_speed_can_be_steered() -> bool:
	var momentum := AirMomentum.new()
	var fastest := momentum.start(Vector2(0, -20)).length()
	t.check(is_equal_approx(fastest, AirMomentum.MAX_SPEED), "no blast is faster than that")
	t.check(is_equal_approx(momentum.start(Vector2(0, -1.7)).length(), AirMomentum.MIN_SPEED), "nor a dead stop")
	t.check_eq(momentum.start(Vector2(0, 0.1)), Vector2(0, 0.1), "one right underfoot only lifts")
	var flight := Vector2(0, -9)
	for i in 165:
		flight = momentum.steer(flight, Vector2(1, 0), 1.0 / 165.0)
	t.check(flight.is_equal_approx(Vector2(9, 0)), "holding sideways turns it, at the same speed (%s)" % flight)
	for i in 20:
		flight = momentum.steer(flight, Vector2(-1, 0), 1.0 / 165.0)
	t.check(is_equal_approx(flight.length(), 9.0), "right round costs no speed either (%.2f)" % flight.length())
	for i in 60:
		flight = momentum.steer(flight, Vector2(-1, 0), 1.0 / 165.0)
	t.check(flight.distance_to(Vector2(-9, 0)) < 0.01, "and it ends up going the other way (%s)" % flight)
	t.check_eq(momentum.steer(flight, Vector2.ZERO, 0.1), flight, "no keys: it just goes on")
	return true


# Hopping along while whipping the view round: the speed holds, and the hop
# streak never outlives the flight it belongs to.
func test_sharp_steering_keeps_flight_and_streak_together() -> bool:
	await _push_over_field(Vector3.ZERO)
	var movement := t.player.movement
	movement.keys.scripted = true
	movement.keys.held_keys[KEY_W] = true
	movement.keys.held_keys[KEY_SPACE] = true
	movement.keys.held_actions[&"ui_accept"] = true
	t.player.global_position = Vector3(0, -0.6, -20)
	for i in 10:
		await t.physics_frame  # running, so the blast underfoot boosts the run
	var blast := t.player.global_position + Vector3(0, -0.3, 0.2)
	t.player.receive_knockback_rpc(ImpulseThrow.push_for(blast, t.player.global_position))
	t.player.impulse_blast(blast)
	var slowest := INF
	for i in 330:
		if i > 80 and i % 55 == 0:
			t.player.rotation.y += PI * 0.9
		await t.physics_frame
		slowest = minf(slowest, _flat_speed())
	t.check(slowest > AirMomentum.MAX_SPEED - 0.01, "no turn costs speed (slowest %.2f)" % slowest)
	t.check(movement.bhop_count > 0, "the hop streak goes on")
	movement.keys.held_keys.erase(KEY_W)
	t.player.velocity = Vector3(0.5, 0, 0)  # as if a wall had stopped it
	await t.physics_frame
	await t.physics_frame
	t.check(not movement.momentum.active and movement.bhop_count == 0, "losing the flight ends the streak too")
	movement.keys.held_keys[KEY_W] = true
	for hit: bool in [false, true]:
		t.player.global_position = Vector3(0, 0.5, -20)
		t.player.velocity = -t.player.global_basis.z * 3.1  # slower than eight hops make a run
		movement.prev_h_speed = 0.0
		movement.grid.on_floor = false
		movement.bhop_count = 8
		movement.momentum.active = true
		if hit:
			movement.start_knockback()
		await t.physics_frame
		await t.physics_frame
		t.check(not movement.momentum.active, "the flight is over")
		t.check_eq(movement.bhop_count, 0 if hit else 8, "a bat hit ends the streak, hopping faster than it doesn't")
	return true


# The view swells from the blast on, without a jolt, and settles close to normal.
func test_impulse_widens_the_view_smoothly() -> bool:
	await _push_over_field(Vector3(0, 12, -9))
	t.player.camera.fov = SpeedFov.NORMAL
	t.player.movement.speed_fov.hold()
	t.player.impulse_blast(t.player.global_position + Vector3(0, 0, 0.5))
	var last := t.player.camera.fov
	var last_step := 0.0
	var worst_jolt := 0.0
	var early := 0.0
	for i in 200:
		await t.physics_frame
		var step := t.player.camera.fov - last
		worst_jolt = maxf(worst_jolt, absf(step - last_step))
		last_step = step
		last = t.player.camera.fov
		if i == 40:  # 0.24 s, while the push still counts as a knockback
			early = last
	t.check(early > SpeedFov.NORMAL + 1.0, "it starts with the blast (%.1f)" % early)
	t.check(worst_jolt < 0.03, "no jolt (%.3f degrees a tick)" % worst_jolt)
	t.check(last <= SpeedFov.WIDEST + 0.01, "and stays modest (%.1f)" % last)
	return true


func test_bat_hit_does_not_keep_its_speed() -> bool:
	await _push_over_field(Vector3(0, 12, -9))
	t.check(not t.player.movement.momentum.active, "no blast, nothing kept")
	for i in 200:
		await t.physics_frame
	t.check(_flat_speed() < 1.0, "it fades in the air as before (%.2f)" % _flat_speed())
	return true
