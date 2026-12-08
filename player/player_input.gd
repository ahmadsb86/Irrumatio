class_name PlayerInput
extends RefCounted

## Mouse look, item switching and the build / attack / throw buttons for the
## player this peer controls (owning peer only). It never sends RPCs: building,
## swinging and throwing go through player.gd (_build_now,
## perform_attack_attempt, _throw_bat). Holding THROW_BUTTON with the bat
## charges a throw (the arm draws back); releasing it throws.

const MOUSE_SENSITIVITY := 0.1
const PITCH_LIMIT_DEG := 89.9
const ATTACK_COOLDOWN := 0.5
const THROW_BUTTON := MOUSE_BUTTON_RIGHT

var player: Player
## Time.get_ticks_msec() of the last swing or throw, for the HUD's hit
## markers (CombatWatcher); -1 before the first.
var last_attack_ms := -1
var _can_attack := true
## Seconds the throw button has been held; negative while not charging.
var _charge_time := -1.0


func _init(p_player: Player) -> void:
	player = p_player


## Call from the player's _input (owning peer only).
func handle(event: InputEvent) -> void:
	var key := event as InputEventKey
	var mouse_button := event as InputEventMouseButton
	var mouse_motion := event as InputEventMouseMotion

	if key and key.is_pressed() and key.keycode == KEY_ESCAPE:
		var was_visible := Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if was_visible else Input.MOUSE_MODE_VISIBLE

	if player.movement.respawn_left > 0.0:
		return  # waiting to respawn: no looking, swinging or building

	if mouse_motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotate_y(-deg_to_rad(mouse_motion.relative.x) * MOUSE_SENSITIVITY)
		var change: float = -deg_to_rad(mouse_motion.relative.y) * MOUSE_SENSITIVITY
		var limit := deg_to_rad(PITCH_LIMIT_DEG)
		player.camera.rotation.x = clampf(player.camera.rotation.x + change, -limit, limit)

	if key and key.is_pressed() and key.keycode == KEY_P:
		BuildWorld.of(player.get_tree()).print_layout()
	DebugKnockback.handle_input(event, player)  # DEBUG: K knocks you back; strip with player/debug_knockback.gd

	# Item switching: 1 = bat, 2 = build tool, mouse wheel toggles.
	var held_items := player.held_items
	if key and key.is_pressed() and not key.echo:
		if key.keycode == KEY_1:
			held_items.equip(HeldItems.BAT)
		elif key.keycode == KEY_2:
			held_items.equip(HeldItems.BUILD)
	if (
		mouse_button
		and mouse_button.pressed
		and (mouse_button.button_index == MOUSE_BUTTON_WHEEL_UP or mouse_button.button_index == MOUSE_BUTTON_WHEEL_DOWN)
	):
		held_items.toggle()
	if not held_items.can_throw():
		_cancel_charge()  # switched away from the bat
	if mouse_button and mouse_button.button_index == THROW_BUTTON:
		if mouse_button.pressed and held_items.can_throw():
			_charge_time = 0.0
		elif not mouse_button.pressed:
			_release_throw()

	# Floor / ramp buttons: switch to the build tool and build right away.
	if event.is_action_pressed("floor"):
		player._build_now(BuildController.FLOOR)
	elif event.is_action_pressed("ramp"):
		player._build_now(BuildController.RAMP)
	elif event.is_action_pressed("attack"):
		if held_items.equipped == HeldItems.BUILD:
			player._build_now(player.build_controller.last_build)  # primary click builds the selected piece
		elif _can_attack and not is_charging():
			_swing()


## Call every frame (owning peer only): grows the charge and draws the arm back.
func tick(delta: float) -> void:
	if is_charging():
		_charge_time += delta
	var drawn := maxf(charge(), 0.0)
	player.held_items.windup.amount = 1.0 - pow(1.0 - drawn, 2.0)  # quick at first, settling at full


func is_charging() -> bool:
	return _charge_time >= 0.0


## The throw's charge (0..1) while charging, otherwise -1.
func charge() -> float:
	return BatThrow.charge_fraction(_charge_time) if is_charging() else -1.0


func _cancel_charge() -> void:
	_charge_time = -1.0


func _release_throw() -> void:
	if not is_charging():
		return
	var power := BatThrow.charge_fraction(_charge_time)
	_cancel_charge()
	last_attack_ms = Time.get_ticks_msec()
	player.hand_cam_playback.travel("slice")  # the arm whips forward
	player._throw_bat(power)


func _swing() -> void:
	# Fists reuse the bat swing; HeldItems already hides the bat once it is thrown.
	player.hand_cam_playback.travel("slice")
	_can_attack = false
	last_attack_ms = Time.get_ticks_msec()
	player.perform_attack_attempt()
	await player.get_tree().create_timer(ATTACK_COOLDOWN).timeout
	_can_attack = true
