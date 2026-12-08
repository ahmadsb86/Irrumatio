class_name PlayerInput
extends RefCounted

## Mouse look, item switching and the build / attack buttons for the player
## this peer controls (owning peer only). It never sends RPCs: building and
## swinging go through player.gd (_build_now / perform_attack_attempt).

const MOUSE_SENSITIVITY := 0.1
const PITCH_LIMIT_DEG := 89.9
const ATTACK_COOLDOWN := 0.5

var player: Player
var _can_attack := true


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

	if mouse_motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotate_y(-deg_to_rad(mouse_motion.relative.x) * MOUSE_SENSITIVITY)
		var change: float = -deg_to_rad(mouse_motion.relative.y) * MOUSE_SENSITIVITY
		var limit := deg_to_rad(PITCH_LIMIT_DEG)
		player.camera.rotation.x = clampf(player.camera.rotation.x + change, -limit, limit)

	if key and key.is_pressed() and key.keycode == KEY_P:
		player.print_building_registry()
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

	# Floor / ramp buttons: switch to the build tool and build right away.
	if event.is_action_pressed("floor"):
		player._build_now(BuildController.FLOOR)
	elif event.is_action_pressed("ramp"):
		player._build_now(BuildController.RAMP)
	elif event.is_action_pressed("attack"):
		if held_items.equipped == HeldItems.BUILD:
			player._build_now(player.build_controller.last_build)  # primary click builds the selected piece
		elif _can_attack:
			_swing()


func _swing() -> void:
	player.hand_cam_playback.travel("slice")
	_can_attack = false
	player.perform_attack_attempt()
	await player.get_tree().create_timer(ATTACK_COOLDOWN).timeout
	_can_attack = true
