class_name ThrowTests
extends RefCounted

## Throwing the bat (BatThrow, ThrownBat, player.gd's throw RPCs), fists once
## it is thrown, and respawning after a fall. Run by tests/test_runner.gd.
## The test player "1" is also the server and stands on floor (0, -1, 0)
## facing -Z.

const TESTS: Array[String] = [
	"test_charge_sets_launch_speed",
	"test_bat_path_hits_bodies_not_the_thrower",
	"test_server_checks_a_throw",
	"test_thrown_bat_hits_like_a_swing",
	"test_fists_deal_less_damage",
	"test_a_landed_bat_vanishes_at_once",
	"test_holding_f_draws_the_arm_back_then_throws",
	"test_right_click_no_longer_throws",
	"test_charge_resets_on_respawn",
	"test_falling_respawns_at_full_health_with_the_bat",
]

const STAND_Y := -0.6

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


func _thrown_bat() -> ThrownBat:
	return t.player.get_node_or_null("ThrownBat") as ThrownBat


func test_charge_sets_launch_speed() -> bool:
	t.check(is_equal_approx(BatThrow.charge_fraction(0.0), 0.0), "no charge at first")
	t.check(is_equal_approx(BatThrow.charge_fraction(BatThrow.MAX_CHARGE_TIME * 0.5), 0.5), "half charge")
	t.check(is_equal_approx(BatThrow.charge_fraction(BatThrow.MAX_CHARGE_TIME * 3.0), 1.0), "charge stops at full")
	var weak := BatThrow.launch_velocity(Vector3.FORWARD, 0.0).length()
	var strong := BatThrow.launch_velocity(Vector3.FORWARD, 1.0).length()
	t.check(is_equal_approx(weak, BatThrow.MIN_SPEED) and is_equal_approx(strong, BatThrow.MAX_SPEED), "speed range")
	var cheat := BatThrow.launch_velocity(Vector3.FORWARD * 50.0, 9.0).length()
	t.check(is_equal_approx(cheat, BatThrow.MAX_SPEED), "a client can't throw harder than a full charge")
	return true


func test_bat_path_hits_bodies_not_the_thrower() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, -2.0))
	var players := t.get_nodes_in_group("players")
	var from := Vector3(0, -0.5, 0)
	t.check(ThrownBat.first_player_hit(from, Vector3(0, -0.5, -3), t.player, players) == other, "path through a body")
	t.check(ThrownBat.first_player_hit(from, Vector3(0.6, -0.5, -3), t.player, players) == null, "path beside it")
	t.check(ThrownBat.first_player_hit(from, Vector3(0, -0.5, 0.5), t.player, players) == null, "never the thrower")
	other.free()
	return true


func test_server_checks_a_throw() -> bool:
	await _aim(0.0)
	var eye := t.player.camera.global_position
	t.player.request_throw.rpc_id(1, eye, Vector3.BACK, 1.0)  # behind the way it faces
	t.check(_thrown_bat() == null and t.player.has_bat, "a throw backwards is refused")
	t.player.request_throw.rpc_id(1, eye + Vector3.UP * 5.0, Vector3.FORWARD, 1.0)
	var bat := _thrown_bat()
	t.check(bat != null and not t.player.has_bat, "a throw ahead is accepted; fists from now on")
	if bat:
		t.check(bat.global_position.distance_to(eye) < 0.5, "a launch point far from the thrower starts at its camera")
	t.player.request_throw.rpc_id(1, eye, Vector3.FORWARD, 1.0)
	t.check(_thrown_bat() == bat, "no second bat until respawning")
	return true


func test_thrown_bat_hits_like_a_swing() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, -3.0))
	await _aim(0.0)
	t.player._throw_bat(1.0)
	for i in 60:
		await t.physics_frame
		if other.movement.knockback_timer > 0.0:
			break
	t.check(other.movement.knockback_timer > 0.0, "the thrown bat knocks the player back")
	t.check(other.velocity.z < -1.0, "pushed the way the bat flew")
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH - PlayerHealth.HIT_DAMAGE), "bat damage")
	var bat := _thrown_bat()
	t.check(bat != null and not bat.flying, "the bat stops at the player it hit")
	other.free()
	return true


func test_fists_deal_less_damage() -> bool:
	var other := _opponent(Vector3(0, STAND_Y, -0.7))
	await _aim(-0.8)
	t.player.has_bat = false  # as after a throw (server's copy)
	t.player.perform_attack_attempt(false)
	t.check(other.movement.knockback_timer > 0.0, "fists still knock back")
	t.check(is_equal_approx(other.health.current, PlayerHealth.MAX_HEALTH - PlayerHealth.FIST_DAMAGE), "fist damage")
	other.free()
	return true


# Thrown straight down at the floor the player stands on: it stops there and
# is gone a moment later.
func test_a_landed_bat_vanishes_at_once() -> bool:
	await _aim(-1.5)
	t.player._throw_bat(0.0)
	for i in 30:
		await t.physics_frame
	var bat := _thrown_bat()
	t.check(bat == null or not bat.flying, "the bat stops on the floor")
	await t.create_timer(ThrownBat.LINGER_TIME + 0.1).timeout
	t.check(not is_instance_valid(bat) or bat.is_queued_for_deletion(), "and is gone right after")
	return true


func _throw_key(pressed: bool) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = PlayerInput.THROW_KEY
	key.pressed = pressed
	return key


func test_holding_f_draws_the_arm_back_then_throws() -> bool:
	await _aim(0.0)
	t.player.held_items.equip(HeldItems.BUILD)
	t.player.player_input.handle(_throw_key(true))
	t.check(t.player.held_items.equipped == HeldItems.BAT, "F takes the bat out")
	t.player.player_input.tick(BatThrow.MAX_CHARGE_TIME)
	t.check(t.player.held_items.windup.amount > 0.99, "a full charge draws the arm all the way back")
	t.check(is_equal_approx(t.player.player_input.charge(), 1.0), "the charge bar is full")
	t.player.player_input.handle(_throw_key(false))
	t.player.player_input.tick(0.0)
	t.check(is_zero_approx(t.player.held_items.windup.amount), "the arm comes forward on release")
	t.check(_thrown_bat() != null, "releasing throws the bat")
	t.check(t.player.player_input.charge() < 0.0, "the charge bar hides after the throw")
	t.check(not t.player.held_items.has_bat and not t.player.held_items.can_throw(), "fists in hand")
	return true


func test_right_click_no_longer_throws() -> bool:
	await _aim(0.0)
	var press := InputEventMouseButton.new()
	press.button_index = PlayerInput.HEAVY_BUTTON
	press.pressed = true
	t.player.player_input.handle(press)
	t.player.player_input.tick(0.5)
	t.check(t.player.player_input.charge() < 0.0, "right click does not charge a throw")
	t.check(t.player.held_items.has_bat, "and keeps the bat")
	return true


# A throw being charged is dropped by a respawn countdown (and a stun).
func test_charge_resets_on_respawn() -> bool:
	await _aim(0.0)
	t.player.player_input.handle(_throw_key(true))
	t.player.player_input.tick(0.6)
	t.check(t.player.player_input.charge() > 0.5, "charging")
	t.player.respawn_countdown(0.2)
	t.check(t.player.player_input.charge() < 0.0, "the countdown drops the charge")
	t.player.respawn_rpc()
	t.player.player_input.tick(0.5)
	t.check(t.player.player_input.charge() < 0.0, "still not charging after the respawn (F not pressed again)")
	t.player.player_input.handle(_throw_key(true))
	t.player.player_input.tick(0.3)
	t.player.set_stunned(0.5, true)
	t.check(t.player.player_input.charge() < 0.0, "a heavy stun drops the charge too")
	t.player.player_input.handle(_throw_key(false))
	t.check(_thrown_bat() == null, "nothing is thrown")
	return true


func test_falling_respawns_at_full_health_with_the_bat() -> bool:
	t.player._throw_bat(0.0)
	t.player.health.current = 40.0
	t.player.movement.walk_off.hit_off = true  # who just walks off comes back where it stood
	t.player.global_position = Vector3(0, PlayerMovement.RESPAWN_Y - 1.0, 0)
	await t._physics_frames(ceili((PlayerHealth.RESPAWN_DELAY + 0.3) * Engine.physics_ticks_per_second))
	t.check(t.player.global_position.y > PlayerMovement.RESPAWN_Y, "back on the arena")
	t.check(is_equal_approx(t.player.health.current, PlayerHealth.MAX_HEALTH), "full health after a fall")
	t.check(t.player.has_bat and t.player.held_items.has_bat, "the bat is back after respawning")
	return true
