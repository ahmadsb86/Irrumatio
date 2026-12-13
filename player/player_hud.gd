class_name PlayerHud
extends RefCounted

## The local player's HUD: stats panel (FPS, ping, players), bat hit-box
## corners, knockback vignette, health panel, throw charge bar, item hotbar,
## speedometer, score and build quota, hit markers / damage numbers / hit
## direction, the combat feed, the stun ring (in place of the crosshair), and
## the black wipe on death. Owning peer only; it only reads state and never sends RPCs.

## How long (ms) after an impulse push the knockback vignette stays blue.
const IMPULSE_VIGNETTE_MS := 700

var player: Player
var debug_hud: DebugHud
var hit_box_overlay: HitBoxOverlay
var knockback_vignette: KnockbackVignette
var health_bar: HealthBar
var charge_bar: ChargeBar
var hotbar: Hotbar
var speedometer: Speedometer
var hit_feedback: HitFeedback
var combat_feed: CombatFeed
var match_hud: MatchHud
var stun_indicator: StunIndicator
var death_wipe: DeathWipe
var crosshair: Control
var combat_watcher := CombatWatcher.new()


func _init(p_player: Player) -> void:
	player = p_player
	var hud := player.hud
	hud.show()
	crosshair = hud.get_node("CenterContainer") as Control
	debug_hud = DebugHud.new(hud)
	hit_box_overlay = HitBoxOverlay.new()
	hud.add_child(hit_box_overlay)
	knockback_vignette = KnockbackVignette.new()
	hud.add_child(knockback_vignette)
	health_bar = HealthBar.new()
	hud.add_child(health_bar)
	charge_bar = ChargeBar.new()
	hud.add_child(charge_bar)
	hotbar = Hotbar.new()
	hud.add_child(hotbar)
	speedometer = Speedometer.new()
	hud.add_child(speedometer)
	hit_feedback = HitFeedback.new(player)
	hud.add_child(hit_feedback)
	combat_feed = CombatFeed.new(player)
	hud.add_child(combat_feed)
	stun_indicator = StunIndicator.new()
	hud.add_child(stun_indicator)
	death_wipe = DeathWipe.new()
	hud.add_child(death_wipe)  # covers the HUD below it
	match_hud = MatchHud.new()
	hud.add_child(match_hud)  # last: score and the respawn countdown show over the wipe
	_connect_combat_events()
	player.movement.respawned.connect(death_wipe.on_respawned)


## Call once per rendered frame.
func update(delta: float) -> void:
	debug_hud.update(delta, player.get_tree())
	knockback_vignette.update(delta, player.movement.knocked_back, _vignette_color())
	health_bar.update(player.health.current, delta)
	charge_bar.update(player.player_input.charge())
	var swinging := player.held_items.equipped == HeldItems.BAT
	hit_box_overlay.visible = swinging
	hit_box_overlay.set_in_range(swinging and MeleeHitArea.find_target(player) != null, delta)
	# The crosshair turns red with the corners (white at heat 0).
	crosshair.modulate = Color.WHITE.lerp(HitBoxOverlay.IN_RANGE_COLOR, hit_box_overlay.heat)
	crosshair.visible = not stun_indicator.update(player, delta)  # the stun ring takes its place
	var items := player.held_items
	hotbar.update(items.equipped, items.has_bat, items.smoke_left, items.impulse_left)
	speedometer.update(delta, player.movement.measured_speed, player.movement.bhop_count)
	combat_watcher.update(player, player.player_input.last_attack_ms)
	hit_feedback.update(delta)
	match_hud.update(player)
	death_wipe.update(delta, player.global_position, player.movement.respawn_left > 0.0)


## Blue just after an impulse push (it arrives with the knockback), else
## purple after a heavy hit, else red. stun_heavy and the impulse time both
## stay until the next push, so the colour holds as the vignette fades.
func _vignette_color() -> Color:
	var since_impulse := Time.get_ticks_msec() - hit_feedback.last_impulse_ms
	if hit_feedback.last_impulse_ms >= 0 and since_impulse < IMPULSE_VIGNETTE_MS:
		return KnockbackVignette.IMPULSE_COLOR
	return KnockbackVignette.HEAVY_COLOR if player.stun_heavy else KnockbackVignette.LIGHT_COLOR


func _connect_combat_events() -> void:
	combat_watcher.opponent_hurt.connect(hit_feedback.on_opponent_hurt)
	combat_watcher.opponent_down.connect(hit_feedback.on_opponent_down)
	combat_watcher.opponent_down.connect(combat_feed.on_opponent_down)
	combat_watcher.self_hurt.connect(hit_feedback.on_self_hurt)
	combat_watcher.self_down.connect(combat_feed.on_self_down)
	combat_watcher.player_joined.connect(combat_feed.on_player_joined)
	combat_watcher.player_left.connect(combat_feed.on_player_left)


## For players this peer doesn't own: hide their HUD and first-person arm.
## The arm rig lives in the HUD's SubViewport, which shares the main World3D,
## and a CanvasLayer cuts it off from the player's transform. So every
## player's rig sits at the same spot in the world, and the local HandCam drew
## the other players' (unanimated) arms on top of its own.
static func hide_for_remote(player: Player) -> void:
	player.hud.hide()
	var viewport := player.get_node("HUD/SubViewportContainer/SubViewport") as SubViewport
	(viewport.get_node("HandCam/Rig_Medium") as Node3D).visible = false
	viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
