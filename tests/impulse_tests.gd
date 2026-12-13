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
	key.keycode = KEY_4
	key.pressed = true
	t.player.player_input.handle(key)
	t.check(t.player.held_items.equipped == HeldItems.IMPULSE, "4 takes out the impulse grenade")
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
	t.player.respawn_rpc()
	t.check(t.player.held_items.impulse_left == ImpulseThrow.PER_LIFE, "the owner's count is full after a respawn")
	t.player.impulse_left = 0
	t.player._server_respawn()
	t.check(t.player.impulse_left == ImpulseThrow.PER_LIFE, "the server's count is full again")
	return true


# A floor built 2 m in front of the thrower takes a light hit from
# a thrown bat: first damaged, then broken by a second throw.
func test_thrown_bat_hits_a_build_like_a_light_swing() -> bool:
	var world := BuildWorld.of(t.player.get_tree())
	var cell := Vector3(0, -1, -2)
	world.add_piece(cell, PlacementRules.FLOOR)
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
