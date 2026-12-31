class_name PlayerInput
extends RefCounted

## Mouse look, item switching and the build / attack / throw buttons for the
## player this peer controls (owning peer only). It never sends RPCs: building,
## swinging and throwing go through player.gd (_build_now,
## perform_attack_attempt, _throw_bat). With the bat (or fists) out, the
## attack button swings light and HEAVY_BUTTON swings heavy (AttackRules).
## Holding THROW_KEY charges a bat throw (it takes the bat out; the arm
## draws back); releasing it throws. With a grenade out (smoke or impulse),
## holding the attack button charges its throw the same way; with the smoke,
## HEAVY_BUTTON drops one on the cell the player stands in. With the build
## tool out, the attack button builds a floor and HEAVY_BUTTON a ramp. With a teleport out,
## the attack button places it and HEAVY_BUTTON picks one of your own
## back up. Any stun stops building; a heavy stun also
## stops swinging and throwing. The floor and ramp actions (mouse buttons) take
## the build tool out and build in one press; HeldItems.KEYS and the mouse wheel
## switch items (HeldItems has the rules). SHOP_KEY opens and
## closes the buy screen, which takes everything here while it is open (blocked).
## The keys here are the default ones: Keybinds turns what the player set into them first.

const MOUSE_SENSITIVITY := 0.1
const PITCH_LIMIT_DEG := 89.9
const HEAVY_BUTTON := MOUSE_BUTTON_RIGHT
const THROW_KEY := KEY_F
const SHOP_KEY := KEY_C
## Held beside an opponent's teleporter to capture it (read in Player._physics_process).
const CAPTURE_KEY := KEY_R
## Goes through the teleporter the player is on or over (read in TeleportStep).
const TELEPORT_KEY := KEY_ALT
## A swing clicked this long (seconds) before the last one's cooldown ends is
## kept and comes the moment it does, never sooner.
const SWING_BUFFER := 0.08

var player: Player
## Time.get_ticks_msec() of the last swing or throw, for the HUD's hit
## markers (CombatWatcher); -1 before the first.
var last_attack_ms := -1
## Whether that was a heavy swing (a throw is not).
var last_attack_heavy := false
var _can_attack := true
var _cooldown_ends_ms := 0
## A click waiting for the cooldown, and the item it was made with.
var _swing_kept := false
var _kept_heavy := false
var _kept_item := HeldItems.BAT
## Seconds the throw button has been held; negative while not charging.
var _charge_time := -1.0
## The item being charged (HeldItems.BAT or SMOKE).
var _charge_item := HeldItems.BAT


func _init(p_player: Player) -> void:
	player = p_player


## Call from the player's _input (owning peer only).
func handle(event: InputEvent) -> void:
	var key := event as InputEventKey
	var mouse_button := event as InputEventMouseButton
	var mouse_motion := event as InputEventMouseMotion

	if key and _handle_shop_key(key):
		return
	if key and key.is_pressed() and not key.echo and key.keycode == KEY_ESCAPE:
		var pause := PauseMenu.of(player.get_tree())
		if pause:
			pause.toggle()
			return
		var was_visible := Input.mouse_mode == Input.MOUSE_MODE_VISIBLE
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if was_visible else Input.MOUSE_MODE_VISIBLE

	if blocked() or player.movement.respawn_left > 0.0:
		return  # buying or waiting to respawn: no looking, swinging or building

	if mouse_motion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		player.rotate_y(-deg_to_rad(mouse_motion.relative.x) * MOUSE_SENSITIVITY * Settings.sensitivity)
		var change: float = -deg_to_rad(mouse_motion.relative.y) * MOUSE_SENSITIVITY * Settings.sensitivity
		var limit := deg_to_rad(PITCH_LIMIT_DEG)
		player.camera.rotation.x = clampf(player.camera.rotation.x + change, -limit, limit)

	if key and key.is_pressed() and key.keycode == KEY_P:
		BuildWorld.of(player.get_tree()).print_layout()
	DebugKnockback.handle_input(event, player)  # DEBUG: K knocks you back; strip with player/debug_knockback.gd

	# Item switching: a key per item, mouse wheel cycles.
	var held_items := player.held_items
	if key and key.is_pressed() and not key.echo:
		var item: Variant = HeldItems.KEYS.find_key(key.keycode)
		if item != null:
			held_items.equip(item as String)
	if mouse_button and mouse_button.pressed:
		if mouse_button.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			held_items.cycle(1)
		elif mouse_button.button_index == MOUSE_BUTTON_WHEEL_UP:
			held_items.cycle(-1)
	if held_items.equipped != _charge_item or not held_items.can_throw() or player.is_heavy_stunned():
		_charge_time = -1.0  # switched away from what was charging, or heavy-stunned
	if key and key.keycode == THROW_KEY and not key.echo:
		if key.pressed and held_items.has_bat and not is_charging():
			held_items.equip(HeldItems.BAT)
			_start_charge(HeldItems.BAT)
		elif not key.pressed and _charge_item == HeldItems.BAT:
			_release_throw()
	if _charge_item != HeldItems.BAT and event.is_action_released("attack"):
		_release_throw()

	# Floor / ramp buttons: take the build tool out and build right away.
	if event.is_action_pressed("floor"):
		player._build_now(BuildController.FLOOR)
	elif event.is_action_pressed("ramp"):
		player._build_now(BuildController.RAMP)
	elif event.is_action_pressed("attack"):
		player.build_controller.clicked = ""
		if held_items.equipped == HeldItems.BUILD:
			_click_build(BuildController.FLOOR)
		elif held_items.equipped == HeldItems.SMOKE or held_items.equipped == HeldItems.IMPULSE:
			_start_charge(held_items.equipped)  # hold to charge, release to throw
		elif HeldItems.is_teleport(held_items.equipped):
			player._place_teleport()
		else:
			_try_swing(false)
	elif mouse_button and mouse_button.pressed and mouse_button.button_index == HEAVY_BUTTON:
		if held_items.equipped == HeldItems.BAT:
			_try_swing(true)
		elif held_items.equipped == HeldItems.BUILD:
			_click_build(BuildController.RAMP)
		elif held_items.equipped == HeldItems.SMOKE and held_items.can_throw() and not is_charging():
			if not player.is_heavy_stunned():
				player._drop_smoke()  # a cloud on the cell you stand in
		elif HeldItems.is_teleport(held_items.equipped):
			player._lift_teleport()


func _click_build(kind: String) -> void:
	player.build_controller.clicked = kind
	player._build_now(kind)


## True while the buy screen or the pause menu has the mouse: nothing may swing,
## throw or build (walking still works).
func blocked() -> bool:
	if PauseMenu.is_open_in(player.get_tree()):
		return true
	return player.player_hud != null and player.player_hud.shop.is_open()


# SHOP_KEY toggles the buy screen; Escape closes it before it does anything else.
# True when the key was used up.
func _handle_shop_key(key: InputEventKey) -> bool:
	if player.player_hud == null or not key.pressed or key.echo:
		return false
	if PauseMenu.is_open_in(player.get_tree()):
		return false  # it is on top: its keys first
	var shop := player.player_hud.shop
	if key.keycode == SHOP_KEY:
		shop.toggle()
		return true
	if key.keycode == KEY_ESCAPE and shop.is_open():
		shop.close()
		return true
	return false


## Call every frame (owning peer only): grows the charge and draws the arm back.
func tick(delta: float) -> void:
	if not _may_swing_kept():
		_swing_kept = false
	if is_charging():
		_charge_time += delta
	var drawn := maxf(charge(), 0.0)
	player.held_items.windup.amount = 1.0 - pow(1.0 - drawn, 2.0)  # quick at first, settling at full
	player.held_items.tick(delta)


func is_charging() -> bool:
	return _charge_time >= 0.0


## The throw's charge (0..1) while charging, otherwise -1.
func charge() -> float:
	return BatThrow.charge_fraction(_charge_time) if is_charging() else -1.0


## Starts charging a throw of `item`, if it can be thrown now.
func _start_charge(item: String) -> void:
	if is_charging() or player.is_heavy_stunned() or not player.held_items.can_throw():
		return
	_charge_item = item
	_charge_time = 0.0
	_swing_kept = false


## Drops a throw being charged and a click being kept (the shop, a stun, a respawn).
func cancel_charge() -> void:
	_charge_time = -1.0
	_swing_kept = false


func _release_throw() -> void:
	if not is_charging():
		return
	var power := BatThrow.charge_fraction(_charge_time)
	cancel_charge()
	last_attack_ms = Time.get_ticks_msec()
	last_attack_heavy = false
	player.held_items.motion.play_throw()
	if _charge_item == HeldItems.SMOKE:
		player._throw_smoke(power)
	elif _charge_item == HeldItems.IMPULSE:
		player._throw_impulse(power)
	else:
		player._throw_bat(power)


func _try_swing(heavy: bool) -> void:
	if is_charging() or player.is_heavy_stunned():
		return
	if _can_attack:
		_swing(heavy)
	elif player.movement.bhop_enabled and _cooldown_ends_ms - ReplayClock.now_ms() <= int(SWING_BUFFER * 1000.0):
		# Not for replays and bots (they turn bhop_enabled off): the simulator loses these clicks.
		_swing_kept = true
		_kept_heavy = heavy
		_kept_item = player.held_items.equipped


# False once anything happened that a kept click must not outlive.
func _may_swing_kept() -> bool:
	if not _swing_kept or blocked() or player.movement.respawn_left > 0.0:
		return false
	return player.held_items.equipped == _kept_item and not is_charging() and not player.is_heavy_stunned()


func _swing(heavy: bool) -> void:
	# Fists reuse the bat swing; HeldItems already hides the bat once it is thrown.
	if heavy:
		player.held_items.motion.play_heavy()  # a big sweep
	else:
		player.held_items.motion.play_stab()  # a quick poke
	_can_attack = false
	_swing_kept = false
	last_attack_ms = Time.get_ticks_msec()
	last_attack_heavy = heavy
	_cooldown_ends_ms = ReplayClock.now_ms() + int(AttackRules.cooldown(heavy) * 1000.0)
	player.perform_attack_attempt(heavy)
	await player.get_tree().create_timer(AttackRules.cooldown(heavy)).timeout
	_can_attack = true
	if _may_swing_kept():
		_swing(_kept_heavy)
	_swing_kept = false
