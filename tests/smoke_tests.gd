class_name SmokeTests
extends RefCounted

## The smoke grenade (SmokeThrow, ThrownSmoke, SmokeCloud, the smoke RPCs),
## the third item slot, and the mouse-only build buttons. Run by
## tests/test_runner.gd. The test player "1" is also the server and stands on
## floor (0, -1, 0) facing -Z.

const TESTS: Array[String] = [
	"test_landing_cell_and_cloud_box",
	"test_cloud_has_no_collision_and_goes_away",
	"test_server_checks_a_smoke_throw",
	"test_thrown_smoke_pops_one_cell",
	"test_f_throws_the_bat_not_the_smoke",
	"test_click_hold_throws_smoke",
	"test_right_click_drops_smoke_here",
	"test_respawn_refills_smoke",
	"test_building_is_on_mouse_buttons_only",
	"test_stun_ring_colour_and_fade",
]

var t: TestRunner


func _init(runner: TestRunner) -> void:
	t = runner


func _aim(pitch: float) -> void:
	t.player.rotation.y = 0.0
	t.player.camera.rotation.x = pitch
	for i in 2:
		await t.physics_frame


func _thrown() -> ThrownSmoke:
	return t.player.get_node_or_null("ThrownSmoke") as ThrownSmoke


func _clouds() -> Array[SmokeCloud]:
	var out: Array[SmokeCloud] = []
	for child: Node in t.player.get_children():
		if child is SmokeCloud and not child.is_queued_for_deletion():
			out.append(child as SmokeCloud)
	return out


func _key(keycode: Key, pressed: bool) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = keycode
	key.pressed = pressed
	return key


func _wait_for_cloud() -> void:
	for i in 120:
		await t.physics_frame
		if not _clouds().is_empty():
			return


func test_landing_cell_and_cloud_box() -> bool:
	var down := Vector3(1, -5, 0)
	t.check_eq(
		SmokeThrow.landing_cell(Vector3(2.3, -1.0, 0.1), down), Vector3(2, -1, 0), "on a floor: the cell over it"
	)
	# Stopped on the face of something at x = 3.5, flying +X: the cell in front of it.
	t.check_eq(SmokeThrow.landing_cell(Vector3(3.5, -0.6, 0.0), Vector3(8, 0, 0)), Vector3(3, -1, 0), "on a wall face")
	var cells := SmokeThrow.cloud_cells(Vector3(2, -1, 0))
	t.check_eq(cells.size(), 27, "3 x 3 x 3 cells")
	t.check(cells.has(Vector3(1, -1, -1)) and cells.has(Vector3(3, 1, 1)), "centred across, rising from the floor")
	t.check(not cells.has(Vector3(2, -2, 0)), "nothing below the landing cell")
	var box := SmokeThrow.cloud_box(Vector3(2, -1, 0))
	t.check(box.position.is_equal_approx(Vector3(0.5, -1, -1.5)), "box starts on cell walls")
	t.check(box.size.is_equal_approx(Vector3(3, 3, 3)), "exactly 3 x 3 x 3")
	t.check_eq(SmokeThrow.standing_cell(Vector3(3.2, -0.62, 0.1)), Vector3(3, -1, 0), "standing on floor (3, -1, 0)")
	var weak := SmokeThrow.launch_velocity(Vector3.FORWARD * 9.0, 0.0).length()
	var strong := SmokeThrow.launch_velocity(Vector3.FORWARD, 7.0).length()
	t.check(
		is_equal_approx(weak, SmokeThrow.MIN_SPEED) and is_equal_approx(strong, SmokeThrow.MAX_SPEED), "speed range"
	)
	return true


func test_cloud_has_no_collision_and_goes_away() -> bool:
	var cloud := SmokeCloud.new()
	t.player.add_child(cloud)
	cloud.pop(Vector3(0, -1, -1), 0.5)
	t.check(cloud.find_children("*", "CollisionObject3D").is_empty(), "nothing to bump into")
	var space := t.player.get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(Vector3(0, -0.5, 0.5), Vector3(0, -0.5, -2.5), ThrownSmoke.WORLD_MASK)
	t.check(space.intersect_ray(ray).is_empty(), "a ray through the cloud hits nothing")
	await t.create_timer(0.7).timeout
	t.check(not is_instance_valid(cloud) or cloud.is_queued_for_deletion(), "gone when its time is up")
	return true


func test_server_checks_a_smoke_throw() -> bool:
	await _aim(0.0)
	var eye := t.player.camera.global_position
	t.player.request_smoke.rpc_id(1, eye, Vector3.BACK, 1.0)
	t.check(_thrown() == null and t.player.smoke_left == SmokeThrow.PER_LIFE, "a throw backwards is refused")
	t.player.set_stunned(0.5, true)
	t.player.request_smoke.rpc_id(1, eye, Vector3.FORWARD, 1.0)
	t.check(_thrown() == null, "refused in a heavy stun")
	t.player.stun_left = 0.0
	for i in SmokeThrow.PER_LIFE:
		t.player.request_smoke.rpc_id(1, eye, Vector3.FORWARD, 1.0)
	t.check(t.player.smoke_left == 0 and t.player.held_items.smoke_left == 0, "every smoke used")
	var last := _thrown()
	t.player.request_smoke.rpc_id(1, eye, Vector3.FORWARD, 1.0)
	t.check(_thrown() == last, "none left: refused")
	return true


# Thrown down at the floor ahead: the cloud fills that floor's cell.
func test_thrown_smoke_pops_one_cell() -> bool:
	await _aim(-1.2)
	t.player._throw_smoke(0.0)
	await _wait_for_cloud()
	var clouds := _clouds()
	t.check(clouds.size() == 1, "one cloud")
	if clouds.size() == 1:
		var centre := clouds[0].global_position
		t.check(
			is_equal_approx(centre.y, -1.0 + SmokeCloud.VISUAL_SIZE * 0.5), "resting on the floor, centred on the cell"
		)
		t.check(clouds[0].global_basis.is_equal_approx(Basis.IDENTITY), "grid-aligned, not turned")
		t.check(
			is_equal_approx(centre.x, roundf(centre.x)) and is_equal_approx(centre.z, roundf(centre.z)), "on the grid"
		)
	t.check(_thrown() == null, "the grenade is gone once it pops")
	return true


func test_f_throws_the_bat_not_the_smoke() -> bool:
	await _aim(0.0)
	t.player.player_input.handle(_key(KEY_3, true))
	t.check(t.player.held_items.equipped == HeldItems.SMOKE, "3 takes out the smoke")
	t.player.player_input.handle(_key(PlayerInput.THROW_KEY, true))
	t.check(t.player.held_items.equipped == HeldItems.BAT, "F takes the bat out instead")
	t.player.player_input.tick(0.5)
	t.player.player_input.handle(_key(PlayerInput.THROW_KEY, false))
	t.check(_thrown() == null and t.player.smoke_left == SmokeThrow.PER_LIFE, "no smoke thrown")
	t.check(t.player.get_node_or_null("ThrownBat") != null, "the bat is thrown")
	return true


func test_click_hold_throws_smoke() -> bool:
	await _aim(0.0)
	t.player.held_items.equip(HeldItems.SMOKE)
	var click := InputEventAction.new()
	click.action = &"attack"
	click.pressed = true
	t.player.player_input.handle(click)
	t.player.player_input.tick(0.3)
	t.check(t.player.player_input.charge() > 0.0, "holding the attack button charges the smoke")
	var release := InputEventAction.new()
	release.action = &"attack"
	release.pressed = false
	t.player.player_input.handle(release)
	t.check(_thrown() != null, "releasing it throws")
	return true


func test_right_click_drops_smoke_here() -> bool:
	t.player.global_position = Vector3(0, -0.6, 0)
	await _aim(0.0)
	t.player.held_items.equip(HeldItems.SMOKE)
	var press := InputEventMouseButton.new()
	press.button_index = PlayerInput.HEAVY_BUTTON
	press.pressed = true
	t.player.player_input.handle(press)
	var clouds := _clouds()
	t.check(clouds.size() == 1 and _thrown() == null, "a cloud at once, nothing thrown")
	if clouds.size() == 1:
		var expected := Vector3(0, -1.0 + SmokeCloud.VISUAL_SIZE * 0.5, 0)
		t.check(clouds[0].global_position.is_equal_approx(expected), "in the cell the player stands in")
	t.check(t.player.smoke_left == SmokeThrow.PER_LIFE - 1, "uses one smoke")
	return true


func test_respawn_refills_smoke() -> bool:
	await _aim(0.0)
	t.player._throw_smoke(1.0)
	t.check(t.player.smoke_left == SmokeThrow.PER_LIFE - 1, "one used")
	t.player.respawn_rpc()
	t.check(t.player.held_items.smoke_left == SmokeThrow.PER_LIFE, "the owner's count is full after a respawn")
	t.player.smoke_left = 0
	t.player._server_respawn()
	t.check(t.player.smoke_left == SmokeThrow.PER_LIFE, "the server's count is full again")
	return true


func _mouse_buttons(action: StringName) -> Array[int]:
	var out: Array[int] = []
	for event: InputEvent in InputMap.action_get_events(action):
		var button := event as InputEventMouseButton
		if button:
			out.append(button.button_index)
		else:
			out.append(-1)  # anything that isn't a mouse button
	return out


func test_building_is_on_mouse_buttons_only() -> bool:
	t.check_eq(_mouse_buttons(&"floor"), [MOUSE_BUTTON_XBUTTON1], "floor: mouse button 8 only")
	t.check_eq(_mouse_buttons(&"ramp"), [MOUSE_BUTTON_MIDDLE], "ramp: middle mouse only")
	t.check(not InputMap.has_action(&"swap_item"), "no swap button on the middle mouse any more")
	return true


func test_stun_ring_colour_and_fade() -> bool:
	t.check(StunIndicator.stun_color(false) == HudStyle.DANGER, "light: red")
	t.check(StunIndicator.stun_color(true) == HudStyle.HEAVY, "heavy: purple")
	var ring := StunIndicator.new()
	t.player.add_child(ring)
	t.check(ring.find_children("*", "Label").is_empty(), "no LIGHT / HEAVY text")
	t.player.set_stunned(0.25, true)
	t.check(ring.update(t.player, 0.01) and ring.visible, "fading in")
	t.player.stun_left = 0.0
	t.check(ring.update(t.player, 0.01), "still fading out right after the stun")
	t.check(not ring.update(t.player, 1.0), "faded away")
	ring.free()
	return true
