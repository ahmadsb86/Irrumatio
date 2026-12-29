class_name OwnSounds
extends RefCounted

## What only this player hears: their hands, throws charging, the fall, the shop, money, the
## countdown to a spawn. It compares what the player's own game knows with
## the frame before. Owning peer only.

const FALLING := -6.0
const FALL_FULL := -16.0
const FALL_DB := -24.0
const COUNT_FROM := 3
## Breaking something pays a moment after the crash, so both are heard.
const PAY_DELAY := 0.14

var player: Player
var _mixer: SoundMixer
var _voices: SoundVoices
var _attack_ms := -1
var _charging := false
var _charge: AudioStreamPlayer
var _wind: AudioStreamPlayer
var _held := ""
var _has_bat := false
var _shop_open := false
var _credits := 0
var _bricks := 0
var _pending := 0
var _countdown := 0.0
var _heavy_pressed := false
var _stun := 0.0


func _init(p_player: Player, voices: SoundVoices, mixer: SoundMixer) -> void:
	player = p_player
	_voices = voices
	_mixer = mixer
	_attack_ms = player.player_input.last_attack_ms
	_remember()
	player.movement.respawned.connect(_on_respawned)


## The button tells a light swing from a heavy one.
func on_input(event: InputEvent) -> void:
	var button := event as InputEventMouseButton
	if button == null or not button.pressed:
		return
	if button.button_index == MOUSE_BUTTON_LEFT or button.button_index == PlayerInput.HEAVY_BUTTON:
		_heavy_pressed = button.button_index == PlayerInput.HEAVY_BUTTON
	if _wants_to_build(button.button_index) and not player.build_controller.can_pay():
		_voices.play("build_no")


## Call once per frame.
func update() -> void:
	_hands()
	_fall()
	_money()
	_count()
	if player.stun_left > _stun and player.is_heavy_stunned():
		_mixer.stun(1.0)
	_stun = player.stun_left
	_remember()


func is_waiting() -> bool:
	return player.movement.respawn_left > 0.0


func stop() -> void:
	_voices.stop(_charge)
	_voices.stop(_wind)


func _wants_to_build(button: MouseButton) -> bool:
	if player.player_input.blocked() or is_waiting():
		return false
	if button == MOUSE_BUTTON_XBUTTON1 or button == MOUSE_BUTTON_MIDDLE:
		return true
	var clicks := button == MOUSE_BUTTON_LEFT or button == MOUSE_BUTTON_RIGHT
	return clicks and player.held_items.equipped == HeldItems.BUILD


func _hands() -> void:
	var charging := player.player_input.is_charging()
	if charging and not _charging:
		_charge = _voices.play("charge")
	elif _charging and not charging and _voices.is_playing(_charge, "charge"):
		_voices.stop(_charge)
	var attack := player.player_input.last_attack_ms
	if attack != _attack_ms:
		_attack_ms = attack
		if _charging:
			_voices.play("throw")
		else:
			var fist := not player.held_items.has_bat
			_voices.play("swing_heavy" if _heavy_pressed and not fist else ("swing_fist" if fist else "swing_light"))
	elif not is_waiting():
		var held := player.held_items.equipped
		var bat := held == HeldItems.BAT and player.held_items.has_bat
		if held != _held or (bat and not _has_bat):
			_voices.play("equip_bat" if bat else "equip")
	_charging = charging


func _fall() -> void:
	var speed := player.velocity.y
	var falling := speed < FALLING and not player.movement.on_floor() and not is_waiting()
	if not falling:
		if _voices.is_playing(_wind, "fall_wind"):
			_voices.stop(_wind, 0.2)
		_wind = null
		return
	if not _voices.is_playing(_wind, "fall_wind"):
		_wind = _voices.play("fall_wind", SoundMixer.OWN, FALL_DB)
	if _wind:
		_wind.volume_db = remap(clampf(speed, FALL_FULL, FALLING), FALLING, FALL_FULL, FALL_DB, 0.0)


func _money() -> void:
	var open := player.player_hud.shop.is_open()
	if open != _shop_open:
		_voices.play("shop_open" if open else "shop_close", SoundMixer.INTERFACE)
	var pending := _pending_now()
	if pending > _pending and player.credits < _credits:
		_voices.play("buy", SoundMixer.INTERFACE)
	elif pending < _pending and player.credits > _credits:
		_voices.play("refund", SoundMixer.INTERFACE)
	elif player.bricks > _bricks and player.credits == _credits:
		var tree := player.get_tree()
		tree.create_timer(PAY_DELAY).timeout.connect(_voices.play.bind("brick", SoundMixer.INTERFACE))


func _count() -> void:
	var left := player.movement.respawn_left
	if left > 0.0 and _countdown > 0.0 and ceili(left) < ceili(_countdown) and ceili(left) <= COUNT_FROM:
		_voices.play("count", SoundMixer.INTERFACE)


func _on_respawned() -> void:
	_voices.play("count_go", SoundMixer.INTERFACE)


func _remember() -> void:
	_held = player.held_items.equipped
	_has_bat = player.held_items.has_bat
	_shop_open = player.player_hud.shop.is_open()
	_credits = player.credits
	_bricks = player.bricks
	_pending = _pending_now()
	_countdown = player.movement.respawn_left


func _pending_now() -> int:
	var total := 0
	for item: String in player.pending:
		total += ShopRules.pending_count(player.pending, item)
	return total
