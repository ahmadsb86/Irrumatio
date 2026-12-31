class_name PlayerHud
extends RefCounted

## The local player's HUD: minimap, stats (FPS, ping, players), bat hit-box
## corners, knockback vignette, health panel, throw charge bar, item hotbar
## with the held tool's buttons over it, speedometer, slide, credits, bricks, score, flags,
## hit markers / damage numbers / hit
## direction, the combat feed, the stun ring (in place of the crosshair),
## the black wipe on death, the winner and the buy screen. Owning peer only; it only reads state and never
## sends RPCs (the buy screen's clicks go through Player.buy / refund).

## How long (ms) after an impulse push the knockback vignette stays blue.
const IMPULSE_VIGNETTE_MS := 700

var player: Player
var minimap: Minimap
var debug_hud: DebugHud
var hit_box_overlay: HitBoxOverlay
var knockback_vignette: KnockbackVignette
var health_bar: HealthBar
var charge_bar: ChargeBar
var hotbar: Hotbar
var tool_hints: ToolHintPanel
var speedometer: Speedometer
var slide_chip: SlideChip
var hit_feedback: HitFeedback
var combat_feed: CombatFeed
var credits_chip: CreditsChip
var bricks_chip: BricksChip
var match_hud: MatchHud
var flag_hud: FlagHud
var win_banner: WinBanner
var shop: BuyControl
var stun_indicator: StunIndicator
var capture_ring: CaptureRing
var death_wipe: DeathWipe
var crosshair: Control
var combat_watcher := CombatWatcher.new()
## What the player's own camera does about all this (shake, landings).
var camera_feel: CameraFeel
## Captures by each team so far, ours first; -1 until first counted, so joining late is no capture.
var _captures := -Vector2i.ONE


func _init(p_player: Player) -> void:
	player = p_player
	player.hud.show()
	crosshair = player.hud.get_node("CenterContainer") as Control
	(player.get_node("HUD/SubViewportContainer/SubViewport") as SubViewport).msaa_3d = player.get_window().msaa_3d
	(player.get_node("HUD/SubViewportContainer/SubViewport/HandCam") as Camera3D).environment = (
		Graphics.hand_environment()
	)
	var hud := HudScale.new()
	player.hud.add_child(hud)
	minimap = Minimap.new()
	hud.add_child(minimap)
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
	tool_hints = ToolHintPanel.new()
	hud.add_child(tool_hints)
	speedometer = Speedometer.new()
	hud.add_child(speedometer)
	slide_chip = SlideChip.new()
	hud.add_child(slide_chip)
	credits_chip = CreditsChip.new()
	hud.add_child(credits_chip)
	bricks_chip = BricksChip.new()
	hud.add_child(bricks_chip)
	hit_feedback = HitFeedback.new(player)
	hud.add_child(hit_feedback)
	combat_feed = CombatFeed.new(player)
	hud.add_child(combat_feed)
	stun_indicator = StunIndicator.new()
	hud.add_child(stun_indicator)
	capture_ring = CaptureRing.new()
	hud.add_child(capture_ring)
	death_wipe = DeathWipe.new()
	hud.add_child(death_wipe)  # covers the HUD below it
	match_hud = MatchHud.new()
	hud.add_child(match_hud)  # from here on everything shows over the wipe
	flag_hud = FlagHud.new()
	hud.add_child(flag_hud)
	win_banner = WinBanner.new()
	hud.add_child(win_banner)
	shop = BuyControl.new(player, player.hud)  # last: it takes the mouse
	camera_feel = CameraFeel.new(player)
	camera_feel.listen(combat_watcher, hit_feedback)
	_connect_combat_events()
	player.movement.respawned.connect(death_wipe.on_respawned)


## Call once per rendered frame.
func update(delta: float) -> void:
	player.hud.visible = not PauseMenu.is_open_in(player.get_tree())  # nothing shows through the menu
	minimap.update(player, delta)
	debug_hud.update(player.get_tree())
	knockback_vignette.update(delta, player.movement.knocked_back, _vignette_color())
	health_bar.update(player.health.current, delta)
	charge_bar.update(player.player_input.charge())
	var swinging := player.held_items.equipped == HeldItems.BAT
	hit_box_overlay.visible = swinging
	var in_reach: Player = MeleeHitArea.find_target(player) if swinging else null
	hit_box_overlay.set_in_range(in_reach != null, delta)
	# The crosshair turns red with the corners (white at heat 0).
	crosshair.modulate = Color.WHITE.lerp(HitBoxOverlay.IN_RANGE_COLOR, hit_box_overlay.heat)
	crosshair.visible = not stun_indicator.update(player, delta)  # the stun ring takes its place
	capture_ring.update(player, delta)
	var items := player.held_items
	hotbar.update(items)
	hotbar.update_price(player.build_price(), player.bricks >= player.build_price())
	tool_hints.update(items, Rect2() if shop.is_open() else hotbar.held_rect(), hotbar.bar_rect())
	speedometer.update(delta, player.movement.measured_speed, player.movement.bhop_count)
	slide_chip.update(player.movement.slide)
	combat_watcher.update(player, player.player_input.last_attack_ms)
	camera_feel.update(delta, in_reach)
	hit_feedback.update(delta)
	credits_chip.update(player.credits)
	bricks_chip.update(player.bricks)
	_update_match()
	death_wipe.update(delta, player.global_position, player.movement.respawn_left > 0.0)


## Flags, score, winner and the buy screen. FlagHud.State has MatchState.Flag's values.
func _update_match() -> void:
	var state := MatchState.of(player.get_tree())
	var my_id := str(player.name).to_int()
	var my_team := SeedLayout.team_of(my_id)
	var winner := state.winner()
	var won := winner != MatchRules.NO_TEAM
	shop.update(won)
	match_hud.update(player, not won and not shop.is_open())
	var enemy_flag := state.flag_state[MatchRules.other_team(my_team)]
	flag_hud.update(state.flag_state[my_team], enemy_flag, state.carried_by(my_id) != MatchRules.NO_TEAM)
	win_banner.update(winner, my_team)
	_watch_captures(my_team)


## A capture lights up the sides of the screen (a new match's 0 : 0 doesn't).
func _watch_captures(my_team: int) -> void:
	var now := Vector2i.ZERO
	for p: Player in player.get_tree().get_nodes_in_group("players"):
		if SeedLayout.team_of(str(p.name).to_int()) == my_team:
			now.x += p.points
		else:
			now.y += p.points
	if _captures.x >= 0 and now.x > _captures.x:
		flag_hud.on_capture(true)
	elif _captures.y >= 0 and now.y > _captures.y:
		flag_hud.on_capture(false)
	_captures = now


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
