# CLAUDE.md

Guidance for AI agents (and humans) working in this repository. Read the
**Rules** section before changing anything.

## What this project is

A multiplayer, first-person **melee combat + building** game (repo
`Irrumatio`). It runs on **Summer Engine** (a Godot 4.7 fork) and
still opens in stock Godot 4.6+.

**Vision:** two players or teams spawn at opposite ends of an arena and play
capture the flag: take the other side's flag and bring it home. On the way they
fight in melee, build floors and ramps to cross the void and gain position,
connect mints for credits (their only income), and spend those between lives.

Multiplayer is **ENet** with a **server-authoritative** model. The host is the
server (peer 1).

---

## Rules

These rules are not optional. If a task seems to need breaking one, stop and ask
Haiqa first. Explain which rule it breaks and why.

### 1. Networking and authority (highest priority)

A networking bug can desync every player or let a client cheat. It is the most
expensive kind of bug in this project, so:

1. **Do not change networking code without explicit approval.** This covers:
   - every `@rpc` function;
   - every `.rpc()` / `.rpc_id()` call;
   - `set_multiplayer_authority` and `is_multiplayer_authority` checks;
   - the `MultiplayerSynchronizer` and its `SceneReplicationConfig`;
   - `MultiplayerSpawner` setup;
   - the synced `@export` vars (`sync_*`, `playback_path`);
   - `main.gd`'s peer setup.

   Ask first, even for "harmless" renames or refactors. An RPC is addressed by
   node path and method name, so moving or renaming it breaks the protocol.
2. **All RPCs live in `player.gd`** (or another file named in this section).
   `player_build_net.gd` (`PlayerBuildNet`) is the base class of `Player`, so
   its building RPCs sit on the same player node, under the same names.
   Component scripts (`player/`, `building/`) must never declare or send RPCs.
   They compute things and return them; `player.gd` does the networking.
3. **The server decides shared state.** Shared state is:
   - pieces existing or being deleted, and `building_registry`;
   - hits and knockback;
   - scores, health and any future gameplay state another player can see.

   The flow is always: client sends `rpc_id(1, ...)` request → server validates
   (`multiplayer.is_server()`, reach/distance, occupancy) → server broadcasts the
   result with an `"authority", "call_local"` RPC.
4. **Never trust the client.** A client-side check, such as the registry
   occupancy check before a build request, is only a UX hint. The server must repeat every check that matters.
   Don't remove a server check because "the client already checks it."
5. **Client-only code stays client-only.** These run only for the owning peer and
   never change shared state directly:
   - input;
   - camera, HUD and viewmodel;
   - held items;
   - build targeting.

   Gate them on `synchronizer.is_multiplayer_authority()`.
6. **When unsure which side a piece of logic belongs on, ask.** Say which peer
   runs it, which peers see the effect, and what a malicious client could do
   with it.
7. **Any change near networking must be tested with two instances**, one host
   and one client, not just one host. Check that the client sees the same
   result as the host.

### 2. Scope and changes

- Do what was asked, nothing more. Note unrelated problems in your reply and
  don't fix them unasked.
- Never rewrite a working system as a side effect of a feature. If a feature
  needs a system replaced, propose the replacement first.
- Keep every script **under ~300 lines**. When a file grows past that, split it
  by responsibility (a component `RefCounted`/`Node` per job).
- Prefer editing `.gd` files directly. Create or edit scenes (`.tscn`) through
  Summer/Godot tools, not by hand-editing scene text, unless the change is trivial.
- Don't change collision layers, input actions or project settings without saying so.

### 3. Code style

- **Static typing everywhere** in new code: typed vars (`var x: int`, `:=`),
  typed parameters and return types, typed arrays (`Array[Node3D]`). Cast with
  `as` instead of relying on untyped calls.
- `class_name` on every reusable script. `class_name` first, then `extends`, then a
  `##` doc comment saying what the script is for and which peer runs it.
- Constants in `UPPER_SNAKE`, no magic numbers in logic.
- Comments explain *why*, not *what*.

### 4. Verification before saying "done"

1. Run `tools/verify.ps1` (`powershell -ExecutionPolicy Bypass -File tools\verify.ps1`).
   It must end with "All checks passed". It runs:
   - a compile check of every script (untyped code is a compile error);
   - gdlint and gdformat;
   - the headless tests in `tests/test_runner.gd`;
   - a host + client smoke run.
2. Add or update a test in `tests/test_runner.gd` for any rule you change
   (placement, server checks, registry).
3. Play the game and actually exercise the feature:
   - `summer_play` offscreen, then call `/root/Main:_on_host_pressed`;
   - drive input;
   - check with `summer_game_probe` (screenshot + properties).

   Static checks alone don't count.
4. For networking-adjacent work, run `tools/run_host_client.ps1` (windowed or
   `-Smoke`) and check that both peers behave the same (rule 1.7).
5. Report new errors and warnings honestly. Known smoke-run errors are listed
   under Gotchas; anything else is new.
6. Commit and push after each working feature, so Haiqa can roll back.
   One feature per commit, message explaining *why*.

### 4b. Graphics

- The pause menu picks normal, middle or fast graphics (`Settings.look`). Middle and fast use the
  Mobile renderer over DirectX 12 from the next launch (`user://renderer.cfg`, read through
  `project_settings_override`). Middle is otherwise the normal look, but that renderer has no soft
  shade in corners (SSAO) and harder shadow edges. Fast (`Graphics.Level.FAST`) also has
  `FastLook`, the plain look. Copy a clay with `FastLook.copy_of`, not `.duplicate()`, so the copy
  follows it. Check a new effect in all three (`tools/hitch_test.ps1`, `-Middle`, `-Fast`).
- Drawing runs on a thread of its own (`thread_model=2`): anything that asks the RenderingServer for an
  answer (measured times, reading a picture back) makes the game wait for it. Don't kill a game that is
  closing: it then stays stuck in the graphics driver and slows down the next ones.
- Frame rate: `tools/match_bench.ps1` measures the middle of a match in the exported game.
  Run it before and after anything that could cost frames, `-Level 0` for the fast look.
- The renderer is Forward+ with 4x MSAA (2x on a built-in graphics chip). Colours written
  out as numbers in a shader are linear light, not what a colour picker shows; use
  `uniform vec3 x : source_color` for picked colours.
- Every new model, shader, material or effect must also be shown in `loading/warm_up.gd`.
  Otherwise the game freezes the first time it appears. Check with `tools/hitch_test.ps1`.
  Keep materials shared (static), so they are not built again.

### 5. Working with Haiqa

- When a request can be read more than one way, or a design choice changes how
  the game *feels*, ask (or state the reading you chose) before building.
- Show screenshots of visual changes.
- Keep the original feel unless asked to change it. "Fix" does not mean "redesign."

### 6. Skills

- Skills are off by default, to keep the context window small. Don't move,
  copy or install anything into `.claude/skills/` unless Haiqa asks for it.
- Before using any skill (from `agent-skills/` or anywhere else), **stop and
  ask Haiqa first**. Name the skill and say what it will accomplish for the
  current task. Proceed only after a yes, and use only the skills approved.
- Once approved, read `agent-skills/<skill>/SKILL.md` directly, plus only the
  reference files the task needs.

---

## How to run

- Open the project in Summer Engine (or Godot). The main scene is `Main.tscn`.
- Menu: **HOST**, or an address (`1.2.3.4` or `1.2.3.4:PORT`, default port 9999) and
  **JOIN**. Escape in a game: the host's addresses to copy, settings in tabs, leave.
- Local multiplayer: run two instances. One hosts, the other joins `localhost`.
- A friend far away joins the host's INTERNET address, if the host's router opens
  the port when asked (UPnP), or else its VPN address (Radmin VPN on both PCs).
- A build to send them: `tools/export.ps1` makes `build/Irrumatio.zip`
  (`export_presets.cfg`). Both sides need the same build. It opens a window for a
  moment: the shaders are only baked into the build when the export has a graphics card.
- First-use lag: `tools/hitch_test.ps1` shows everything a match can show in the exported
  game, on a first launch, and prints the worst frame of each step.
- Host + client together: `tools/run_host_client.ps1` (main.gd accepts dev flags
  `--host`, `--join`, `--join=ADDRESS`, `--port=N`, `--smoke-seconds=N` after `--`).
  Each run takes a free port and its own log folder, so several can run at once; `-Port N` picks one.
- Compiled sim (C++, `sim/cpp/`, loaded by `sim/native.py`; builds itself with MSYS2 g++):
  the game's exact rules, for training bots. `python -m sim.bench` measures its speed.
- Learning bot (`bot/`, `sim/cpp/bot/`): `tools/train_bot.ps1 -Run NAME -Hours 8` trains it by self-play in
  the compiled sim and goes on where it stopped; saves in `runs/bot/NAME`. See `bot/README.md`.
- Watch the bot, or play against it: double-click `bot.cmd` (or `python -m bot.show`). A web page on this PC
  only: WATCH is the bot against itself in the compiled sim, PLAY IT opens a real game it joins. The page
  shows the arena like the minimap, all the bot takes in and what it chooses.
  `python -m bot.check_game` lets two bots play the real game unseen.
- Headless sim round trip: `python -m sim.roundtrip` plays clips of every part of a match
  in the compiled sim and the real game and compares every tick. See `sim/README.md`. A change to
  movement, building, combat, health or scoring rules needs the same change in
  `sim/` and a passing round trip.
- Agent skills: Godot skills from awesome-gamedev-agent-skills are stored in
  `agent-skills/`, outside `.claude/skills/`, so they are never loaded by default.
  See rule 6 before using one.
- Agent playtest recipe (Summer MCP):
  1. `summer_play {mode: offscreen, instance: tN}`.
  2. `summer_runtime_call /root/Main/GameSession host`.
  3. The player is `/root/Main/1`.
  4. Send raw `InputEventMouseButton` events for build/attack (floor = button 8,
     ramp = 3 (middle), light attack = 1, heavy attack = 2). Keys 1 / 2 / X / V / Z / Q / E
     pick bat / build tool / cross / ortho / zone / impulse / smoke (`HeldItems.KEYS`), C opens the shop, R (held) captures a teleporter. Bat throw = key F (70), pressed
     then released; with a grenade out, button 1 held then released throws it,
     and with the smoke out button 2 drops it on your cell. Keys use `type: key`. (`type: action` events don't
     reach `_input`: use raw events.)
     These are the default keys; real input goes through `Keybinds` (`user://keybinds.cfg`), so check
     that file first. Game code only names default keys; a new one also goes in `Keybinds.ACTIONS`.

## Architecture

### Networking and authority
- `GameSession` (`/root/Main/GameSession`) hosts, joins and leaves. The peer itself
  is made only in `net/connection.gd`, so a Steam peer can replace ENet there (goal:
  peer to peer, no server costs). Leaving frees the `/root` singletons and reloads
  `Main.tscn`; a new singleton must be added to `GameSession.LEFTOVERS`.
- `main.gd` spawns one `player.tscn` per peer via `add_player_character(id)` and frees
  it when that peer leaves; the node is **named after the peer id**.
- `Main.tscn` has a `MultiplayerSpawner` for `player.tscn`.
- Each player's `MultiplayerSynchronizer` authority is set from its node name in
  `player.gd::_ready()`. The owning peer drives input and physics, and everyone else
  interpolates. (Known: setting this in `_ready` triggers an engine error about
  pending spawns. Fixing it is a networking change, so ask first.)
- Synced state: `sync_position`, `sync_velocity`, `sync_rotation`,
  `playback_path`, and three for looks only (Haiqa, 2026-12-29): `sync_item` (what is in the
  hand), `sync_act` (the last swing or throw), `sync_look` (looking up or down). No rule may
  read those three.

### Files

```
Main.tscn / main.gd            Entry scene: dev launch flags, player spawning        [NETWORK]
net/game_session.gd            GameSession: host, join, leave back to the menu       [NETWORK]
net/connection.gd              Connection: makes the network peer, reads addresses   [NETWORK]
net/host_address.gd            HostAddress: the host's addresses                       [host only]
net/router_port.gd             RouterPort: opens and closes the port on the router (UPnP) [host only]
loading/warm_up.gd             WarmUp: loading screen at launch, shows every piece and effect once unseen (every peer, no RPC)
loading/warm/                  Scripts that add their things to the loading screen, one per subject (animation.gd: smears, held items, falls)
animation/hand/                The first-person hand: HandMoves (every move's poses, contact times), HandClip and HandCarry
                               (easing, no jumps), HandSway (steps, landings, hits, on springs), HandToss, HandSpin (the held
                               tool's 360 as it puts something down; the arm stays still), HandArm (draws it) [owner only]
animation/body/                The body others see: BodyMotion (puts it together), BodyGait (planted feet), BodyGround, BodyStance,
                               BodyMoves / BodyBlows (swings), BodyWeight (lean, squash, hits), BodyFall (knockout), BodyRig (IK) (every peer, no RPCs)
animation/anim_spring.gd       AnimSpring: the spring both use; bat_smear.gd: the streak behind a bat
animation/studio/              Films moves frame by frame, to judge them by eye (sh animation/studio/reel.sh)
audio/                         GameSound (/root/GameSound): all sound and music; listens to local state, no RPCs, off when headless.
                               See audio/README.md; a new sound needs a line in SoundBank.PLAYED
effects/                       Clay bursts, trails and player dust: PlayerDust, ClayTrail, ClayBurst (every peer, no RPCs)
feel/feel_camera.gd            FeelCamera: the drawn camera; Player.camera stays the true eye for aiming [owner only]
feel/                          camera_moves.gd (all shake sizes), camera_feel.gd (what triggers them), feel_spring.gd, ease.gd,
                               jump_assist.gd (coyote time, jump buffer); studio/ films and measures the camera (sh feel/studio/feel_reel.sh)
lighting/graphics.gd           Graphics: what each PC level (FAST, LOW, MEDIUM, HIGH) turns on; costly new effects check Graphics.level
lighting/graphics_guard.gd     GraphicsGuard: lowers the level when the card is too slow
lighting/fast_look.gd          FastLook: what FAST changes in the clay, the land and the HUD
lighting/clouds.gd             Clouds (with cloud_mesh.gd, cloud_clay.gdshader)
scenery/far_clay.gdshader       The land's own quiet clay and haze; its haze numbers follow models/golden_hour.tres (LightingTests checks)
menu/                          MainMenu, PauseMenu (its tabs: PauseMenu._tabs, one file each), the blur behind it (MenuBlur),
                               their parts (MenuKit), Settings (user://settings.cfg)
player.tscn / player.gd        Player root: authority setup, synced state, swing/throw [NETWORK]
                               requests, respawns (restarted by a capture)
player_combat_net.gd           PlayerCombatNet, Player's base class: applying hits     [NETWORK]
                               (teams, knockback, slams, stun), health, knockback RPC
player_build_net.gd            PlayerBuildNet, Player's base class: building RPCs   [NETWORK]
                               (build requests, spawn, deletion, world snapshot)
player_smoke_net.gd            PlayerSmokeNet, Player's base class: smoke RPCs       [NETWORK]
                               (request_smoke / request_smoke_here, spawn_thrown_smoke, drop_smoke, pop_smoke)
player_impulse_net.gd          PlayerImpulseNet, Player's base class: impulse RPCs   [NETWORK]
                               (request_impulse, spawn_thrown_impulse, impulse_blast)
player_teleport_net.gd         PlayerTeleportNet, Player's base class: teleport RPCs  [NETWORK]
                               (request_place_teleport / request_lift_teleport, place_teleport, lift_teleport,
                               set_teleports for joiners, set_teleport_stock to the owner only; request_capture, set_capture, take_teleport)
player_shop_net.gd             PlayerShopNet, Player's base class: credits and buying  [NETWORK]
                               (request_buy / request_refund, set_wallet and set_loadout to the owner only)
player_match_net.gd            PlayerMatchNet, Player's base class: flags, mints,     [NETWORK]
                               captures, match start/end (set_flag, set_mint, set_points; the host's node ticks it)
match/match_rules.gd           MatchRules: the match's numbers, flag touch and drop rules
match/match_state.gd           MatchState: flags and mint holders, one per machine (/root/MatchState), no RPCs
match/match_view.gd            MatchView: shows MatchState in the world (every peer, no RPCs)
teleport/teleport_piece.gd     TeleportPiece: one piece, plain data; teleport_link.gd: a connection
teleport/teleport_rules.gd     TeleportRules: which pieces connect, the spawn ban, what can be captured (pure maths)
teleport/teleport_world.gd     TeleportWorld: placed pieces and live links, one per machine (/root/TeleportWorld), no RPCs
teleport/teleport_view.gd      TeleportView + teleport_tile_fx / _beam: marks and beams (every peer, no RPCs)
teleport/spawn_ban_marks.gd    SpawnBanMarks: the faint X on every square too close to a spawn for a teleporter (every peer, no RPCs)
teleport/teleport_marker.gd    TeleportMarker: a placed piece in 3D, a pole and an emblem facing the camera; beams join tip to tip
teleport/teleport_emblem.gd    TeleportEmblem: the kinds' solid shapes, shared by the marker, the hand and the icons
teleport/teleport_ghost.gd     TeleportGhost: preview of a piece and its links; teleport_model.gd: the small one in the hand [owner only]
player/teleport_step.gd        TeleportStep: moves the player through a link when its bat hits a piece [owner only]
player/teleport_aim.gd         TeleportAim: the floor a held teleport points at or has in front, and its planned links [owner only]
player/shop_rules.gd           ShopRules: prices, limits, what can be bought or refunded
player/flag/                   FlagModel, FlagStand (home / dropped + ring), CarrierMarker (icon + silhouette through walls)
player/player_movement.gd      PlayerMovement: walk, bhop, drift, jump, FOV, measured speed [owner only]
player/slide_move.gd           SlideMove: the bought slide (Ctrl)                     [owner only]
player/air_momentum.gd         AirMomentum: an impulse's speed, kept in the air and through hops [owner only]
player/walk_off.gd             WalkOff: where a fall ends, back where one stood or at the spawn [owner only]
player/walk_off_watch.gd       WalkOffWatch: notices that a player is back from walking off [server only]
player/wall_run.gd             WallRun: latching onto a wall, running, slipping, jumping off [owner only]
player/speed_fov.gd            SpeedFov: the view widens smoothly with speed           [owner only]
player/grid_body.gd            GridBody: grid movement rules (floors, ramps, walls, steps, snap) in place of move_and_slide
player/attack_rules.gd         AttackRules: light/heavy swing cooldowns, stun time, server heavy rate
player/remote_presence.gd      RemotePresence: hides another peer's player while it waits to respawn
player/player_input.gd         PlayerInput: mouse look, item keys, build/attack buttons [owner only]
player/player_animation.gd     PlayerAnimation: remote smoothing, tells BodyMotion what others do; signals `acted` (a move) and
                               `stepped` (a foot came down), for sound and dust
player/viewmodel_motion.gd     ViewmodelMotion: plays the hand's moves (animation/hand)  [owner only]
player/player_hud.gd           PlayerHud: builds/updates the HUD pieces below          [owner only]
player/hud/match_hud.gd        MatchHud: team scores, respawn countdown               [owner only]
player/hud/flag_hud.gd         FlagHud: both flags' state beside the score, carry glow [owner only]
player/hud/credits_chip.gd     CreditsChip: credits, bottom right; draws the coin      [owner only]
player/hud/buy_screen.gd       BuyScreen (+ buy_card.gd, buy_header.gd): the shop      [owner only]
player/hud/buy_control.gd      BuyControl: opens/closes it (C, countdowns), the mouse  [owner only]
player/hud/win_banner.gd       WinBanner: Victory / Defeat                             [owner only]
player/hud/stun_indicator.gd   StunIndicator: centre stun ring, red light / purple heavy, fades in/out [owner only]
player/player_health.gd        PlayerHealth: health, damage, knockback scaling (server decides)
player/hud/capture_ring.gd     CaptureRing: the key beside an enemy teleporter, the ring that fills while it is held [owner only]
player/health_bar.gd           HealthBar: health number, segmented bar                [owner only]
player/charge_bar.gd           ChargeBar: throw charge under the crosshair while charging [owner only]
player/debug_hud.gd            DebugHud: FPS with 1% low, ping, players, under the minimap; F3 hides it [owner only]
player/hud/hud_scale.gd        HudScale: holds the HUD's pieces, bigger on big screens; new pieces go in it, the shop and the menus sit in one each [owner only]
player/hud/minimap.gd          Minimap: top-left arena from above, upright with your own spawn at the bottom, joined tiles in 4 purples by height, glowing teleport links, flags; size and zoom in Settings [owner only]
player/hud/minimap_columns.gd  MinimapColumns: the tiles, kept up to date piece by piece; minimap_marks.gd: flags and your arrow
player/hud/minimap_tiles.gd    MinimapTiles: pure maths, registry -> tiles and their level
tests/minimap_tests.gd         Minimap: levels, topmost piece, ramp halves, widening, both teams' view
player/hud/hud_style.gd        HudStyle: fonts, colours, panels, labels; all caps, no text shadows; draw_shape for smooth filled shapes  [owner only]
player/hud/icon_renderer.gd    IconRenderer: renders a model once into an icon texture [owner only]
player/hud/hotbar.gd           Hotbar: a slot for each item you have, with key, icon and count, no names [owner only]
player/hud/slide_chip.gd       SlideChip: slides left, their key and the cooldown      [owner only]
player/hud/bricks_chip.gd      BricksChip: bricks, above the credits; draws the block  [owner only]
player/hud/price_tag.gd        PriceTag: block + current price on the build slot        [owner only]
player/hud/tool_hint_panel.gd  ToolHintPanel: the held tool's buttons over its slot       [owner only]
player/hud/tool_hints.gd       ToolHints: which buttons do what, as data (update it with any control change);
                               hint_diagram.gd draws the tiny pictures, key_glyph.gd the mouse buttons and keys
player/hud/speedometer.gd      Speedometer: real (measured) horizontal speed + bhop streak [owner only]
player/hud/combat_watcher.gd   CombatWatcher: hits/knockouts/falls/joins from synced health [owner only]
player/hud/hit_feedback.gd     HitFeedback: hit markers, damage numbers, hit direction [owner only]
player/hud/combat_feed.gd      CombatFeed: top-right feed (others' knockouts, falls, joins)  [owner only]
player/hud/ko_banner.gd        KoBanner: "KO" diamond + name when you knock someone out [owner only]
player/hud/death_wipe.gd       DeathWipe: black wipe down for the respawn countdown, wipe away [owner only]
player/held_items.gd           HeldItems: what the viewmodel hand holds, the switching rules, slot order and keys (ORDER, KEYS) [owner only]
player/arm_windup.gd           ArmWindup: draws the viewmodel arm back while a throw charges [owner only]
player/bat_throw.gd            BatThrow: throw rules (charge, launch speed, server checks, knockback)
player/thrown_bat.gd           ThrownBat: a flying bat on every peer; the server's copy finds hits
player/smoke_throw.gd          SmokeThrow: smoke rules (count per life, launch speed, cloud cell)
player/thrown_smoke.gd         ThrownSmoke: a flying smoke grenade on every peer; the server's copy reports the landing
player/impulse_throw.gd        ImpulseThrow: impulse rules (count per life, blast radius, push)
player/impulse_blast.gd        ImpulseBlast: the blue flash where an impulse grenade goes off (every peer)
player/smoke_cloud.gd          SmokeCloud: opaque white 3x3x3-cell grid-aligned cartoon block, no collision (every peer, no RPC); look in smoke_cloud.gdshader
player/melee_hit_area.gd       MeleeHitArea: bat hit area (centre-screen box), knockback [owner only]
player/hit_box_overlay.gd      HitBoxOverlay: hit box corners (red, with the crosshair, when an opponent is in reach) [owner only]
player/knockback_vignette.gd   KnockbackVignette: red (purple after a heavy hit) screen edges while knocked back [owner only]
player/debug_knockback.gd      DebugKnockback: K pushes you back (debug builds, no RPC) [owner only]
building/build_controller.gd   BuildController: build ray targeting + preview         [owner only]
building/placement_rules.gd    PlacementRules: pure placement maths (connection rules)
building/aim_geometry.gd       AimGeometry: piece surfaces + ray/segment distance maths
building/build_preview.gd      BuildPreview: white outline of the next piece, red when it can't be built [owner only]
building/build_world.gd        BuildWorld: the shared registry + piece nodes (one per machine)
building/build_fx.gd           BuildFx: visual pop-in / break-away of pieces (every peer, no RPC)
building/seed_layout.gd        SeedLayout: flag floors (the spawns are the middle ones) and mints, spawn cells/positions per peer id
building/wall_layout.gd       WallLayout: the arena's brown walls, off the grid, the same on every peer
building/wall_view.gd          WallView: their models and colliders, child of BuildWorld (every peer, no RPC)
building/mint_network.gd       MintNetwork: which team's builds connect each mint
building/mint_tile_fx.gd       MintTileFx: the mint tile's look, holder colour, payout pulse
floor.tscn / floor.gd          Buildable floor (class_name Floor); collider is a BoxShape3D
Ramp.tscn / ramp.gd            Buildable ramp (class_name Ramp, get_pointing()); convex wedge collider
Items/*.tscn                   Simple held-item models (render layer 16)
tests/test_runner.gd           Headless tests (placement, server checks, line, spawns, scoring)
tests/test_arena.gd            TestArena: the old arena, kept as the fixture most tests aim at
tests/build_sync_tests.gd      Shared build world, cell naming, snapshot, sender checks
tests/placement_rules_tests.gd PlacementRules on hand-made registries (incl. crosshair sweep)
tests/combat_tests.gd          Bat hit area, knockback, hits never break builds
tests/health_tests.gd          Health, knockback scaling, no slam damage, death + respawn
tests/build_limit_tests.gd     Height limit, one piece per square, building never runs out
tests/build_cost_tests.gd      Build prices: the climb, paying, payback, what the client asks for
tests/match_tests.gd           Flags, mints, match end, the server's side of the shop
tests/match_view_tests.gd      MatchView, builds the same purple for both teams
tests/shop_tests.gd            ShopRules, buy screen, C / countdown wiring
tests/teleport_tests.gd        Teleports: links, server checks, stepping through; teleport_smoke.gd: two processes
tests/connection_tests.gd      Join addresses, the host's addresses, pause menu
tests/hud_tests.gd             HUD size, score flash, feed, pause menu
tests/tool_switch_tests.gd     Item switching through real key and mouse events: keys, wheel, running out, picking up
tests/throw_tests.gd           Bat throw (F), thrown-bat hits, fists, fall respawn, charge reset
tests/animation_tests.gd       Moves end where they should, no jumps or wrist flips, contact times, others see every move
tests/lighting_tests.gd, sound_tests.gd, effects_tests.gd   Light levels, sounds, clay effects
tests/camera_feel_tests.gd, feel_hud_tests.gd, jump_assist_tests.gd   Shake never moves the aim, HUD easing, late and early jumps
tests/swing_buffer_tests.gd    A click just before the cooldown ends swings as it ends, never sooner
tests/attack_tests.gd          Light/heavy, damaged builds, stun, teams, ramps, respawn restart, speed
tests/impulse_tests.gd         Impulse push reach, server checks, blast without damage, thrown bat on builds
tests/walk_off_tests.gd        Walking off against being hit off
tests/wall_tests.gd            Walls: fair layout, stopping the body, wall running, the view's lean
tests/grid_body_tests.gd       GridBody on hand-made registries: landing, walls, ramps, ceilings, edges
tests/smoke_tests.gd           Smoke throw/drop, server checks, cloud cell, refill, mouse build binds, stun ring
tests/tool_hint_tests.gd       ToolHints: every tool has hints, and they match what the buttons do
tests/cost_test.gd             What a frame costs and what each part adds; after tools/export.ps1 run
                               tools/cost_test.ps1 [-Parts] [-GpuIndex 1] [-Exe other build]
tests/match_bench.gd           MatchBench (+ match_bench_mark.gd): frame rate in the middle of a match (tools/match_bench.ps1)
tests/same_answer_tests.gd     The faster ways give the same answers as the plain ones
tests/hitch_test.gd            HitchTest: the lag test's steps (--hitch-test), run by tools/hitch_test.ps1
tools/verify.ps1               Runs every check; tools/run_host_client.ps1 host + client
bot_player/bot_player.gd       BotPlayer (--bot=PORT): presses the learned bot's keys in a game that joined like anyone's, no RPC
bot_player/bot_senses.gd       BotSenses: what that machine knows of the match, as plain data for bot/live.py
bot/                           The learned bot: training, the web page (show.py, page.html), playing the real game (play.py)
replay/                        Dev-only replay (--replay=CLIP --replay-out=OUT): scripted inputs for both
                               players in one offline process (owns both), per-tick state recording
replay/replay_clock.gd         ReplayClock: milliseconds for the rules; counts ticks in a replay
player/player_keys.gd          PlayerKeys: per-player key reads (real keyboard, or a replay script)
sim/cpp/, sim/native.py        Compiled match sim (C++, the game's exact rules) + Python wrapper (sim/README.md)
sim/scenarios.py, roundtrip.py  Clips of every mechanic, compared between sim and game
HitParticles.tscn              One-shot hit VFX (hit_particles.gd adds sparks, ring, flash)
PlayerVisuals.tscn             Character mesh (instanced as "Dummy"); its AnimationTree is off, BodyMotion poses it
```

### Building
- Grid: pieces snap to integer coordinates. `BuildWorld` (`/root/BuildWorld`,
  one per machine, no RPCs) holds the registry (`Vector3 -> String`: `"floor"` or
  `"ramp:x,y,z"`, the ramp's high end) and the piece nodes, each named after its
  cell (`piece_x_y_z`) so paths match on every peer. `player.building_registry`
  is a getter for it. Every peer builds the starting line locally; a joining client
  calls `request_world_state` and replaces it with the server's snapshot.
- Placement (client): `PlacementRules.find_placement` lists every spot the
  original `attempt_floor` / `attempt_ramp` connections allow next to existing
  pieces, then aims at each spot's visible surface (`AimGeometry`: the floor's
  top face, the ramp's slope), using the build ray (`PlacementRules.BUILD_REACH`,
  1.5 m, set by `BuildController`; cut short at the first piece it hits). An
  inferred spot must also come within that reach of the eye, so both kinds of
  build reach equally far. If the ray crosses a
  surface, the nearest one wins (build on the crosshair); otherwise the surface
  closest to the ray past `NEAR_T`, within `SNAP_DISTANCE`, wins (so looking
  ahead still builds the floor ahead; such a placement is `inferred`). While a
  build button is held, later pieces come from the crosshair or from
  the path: `PlacementRules.floor_on_path` fills the first gap in the floor ahead on
  the run, so holding keeps up with a run. The outline then shows only what will be
  built. A requested piece counts as built until the server answers
  (`BuildController.PENDING_TIME`), so ping doesn't slow a run. The camera's own cell is skipped. Ramps always rise the way the player's body faces (yaw snapped to
  the grid). Nothing valid on the ray = nothing built. On top of the rules, a
  separate client check (`PlacementRules.ramp_behind`, in `BuildController.placement_for`)
  refuses a ramp whose centre is behind the player's feet, so holding the ramp
  button on a fresh ramp never drops one behind you. `player._build_now`
  sends `request_floor` / `request_ramp` (in `player_build_net.gd`) via `rpc_id(1)`.
- One piece per square (Haiqa, 2026-12-31): nobody builds above or below a piece, whoever built it
  (`PlacementRules.column_taken`, on client and server). When such a spot is what you aim at, the outline
  shows it in red (`stacked`) and a press builds nothing.
- Server: sender owns the player node, reach check (`SERVER_REACH + 2.0`),
  `PlacementRules.is_allowed` (square free + original connection rules), then
  `spawn_floor` / `spawn_ramp` broadcast to everyone.
- Every floor and ramp costs bricks, a currency of their own (credits are only for the
  shop, and neither turns into the other). Everyone starts with `MatchRules.START_BRICKS`
  (50; Haiqa, 2027-01-01: half the builds). Prices are `MatchRules.BUILD_PRICES`, one price a minute
  from 1 up to 100, the same for both teams (`MatchState.match_time`, which each peer
  counts for itself from the match's start). Breaking a piece pays the breaker the
  price of that moment (`PlayerShopNet._server_pay_for_build` / `_server_piece_broken`,
  told through `set_wallet`). The last price is meant to be out of reach of mints, so
  one broken pays for one built and the number of builds holds. The client asks only
  for what its bricks cover, counting pieces the server hasn't answered yet
  (`BuildController.can_pay`); the outline is red when they don't. Free with
  `PlayerShopNet.free_items`.
- There is no limit on how many, only the height is limited
  (`PlacementRules.in_height_limit`, on client and server): from the spawn
  floors' level up to `BUILD_LEVELS` (4) above it. `BuildWorld.owners` keeps who
  built each piece (also in the join snapshot): it decides mints. Both teams' pieces are the same purple.
- Deletion: swinging the bat at a buildable (`MeleeHitArea.find_piece_cell`, a
  crosshair ray `BREAK_RANGE` long, longer than the build ray; player hits keep
  `RANGE`) sends `request_deletion(cell, heavy)`. The server checks sender,
  stun, the heavy rate and reach. A heavy swing, or a light one on a piece
  already damaged, breaks it (`delete_piece(cell)` broadcasts); a first light
  hit broadcasts `damage_piece(cell)` instead, which tints the piece a pinker
  purple (`BuildWorld.damaged`, `BuildFx.mark_damaged`). A join snapshot does
  not carry the damaged state.
- While the build tool is held, `BuildPreview` outlines the last piece type at
  exactly the spot a press would build. Nobody builds in mid-air or within
  `GROUND_TIME_TO_BUILD` (0.15 s) of landing (`BuildController.in_the_air`; Haiqa, 2027-01-01), so a hop builds nothing and
  whoever is knocked off an edge can't build under itself. With the build tool out,
  left click builds a floor and right click a ramp; the floor/ramp buttons (mouse 8 / middle)
  do the same from any tool, taking it out. A held click only goes on building if it was
  pressed with the build tool in hand (`BuildController.clicked`). Press **P** to print the current registry (to update `SeedLayout`).

### Items in hand
- `HeldItems` (rules in its header): every item has its own slot and key: 1 bat
  (fists once it is thrown), 2 build tool, X cross, V ortho, Z zone, Q impulse, E smoke. The wheel goes
  through them in slot order. What you have none of can't be taken out and is skipped.
- The hand changes only when you switch or when what it holds runs out: then it goes
  back to what was held before that can still be used, else to the bat slot.
- A teleport kind can be held while you own any, placed ones too (that is how they are
  picked up). A picked-up kind comes to hand.

### Walls
- `WallLayout` holds 6 streaks of 2 or 3 brown walls, equal for both teams. They are not in
  the building registry: no cell taken, never built on, broken or sent. `GridBody.walls`
  stops the player, `WallView`'s colliders (layer 8) stop swings, throws and the build ray.
- `WallRun` (owning peer, so no RPCs): touching a long face in the air latches on. W runs
  along it level, no W slips down, a new jump press springs off, a key away from it lets go.
  A streak holds once until the player lands or takes another. `CameraMoves.WALL_LEAN` tilts the view.
- The old line (`SeedLayout.with_line`) has no walls.

### Combat
- Light and heavy swings (`AttackRules`): with the bat (or fists), left click
  (`attack`) is a light swing (the arm stays still, the wrist tips the bat forward; `LIGHT_COOLDOWN` 0.4 s), right click
  (`PlayerInput.HEAVY_BUTTON`) a heavy one (`HEAVY_COOLDOWN` 0.75 s: with the bat an
  overarm wipe, the bat under the hand, ending with bat and arm in one straight line and held until 0.4 s;
  with fists a punch that comes up a little, like an uppercut). The trail of the heavy must bend one way only;
  one move per attack, and the hand stays near its rest (`REACH_MOST` in tests/attack_tests.gd). The hit lands on the
  click. The hand's moves (`HandMoves`) only follow it: a light one has no wind-up, a heavy
  one a quick one for the eye (about 0.035 s). They meet the target 0.05 s
  (light) or 0.075 s (heavy) in, stick there for a moment if they hit, and are home before the
  cooldown ends. The camera's shake uses the same times. A click up to
  `PlayerInput.SWING_BUFFER` before the cooldown ends swings as it ends. Switching items
  lowers one and raises the next; the bat is tossed and caught. Both call
  `perform_attack_attempt(heavy)`. Every hit on a player stuns it for
  `STUN_TIME` (0.5 s, light and heavy alike): the server broadcasts
  `set_stunned(seconds, heavy)`. Any stun blocks building (`_server_can_act`:
  `request_floor/ramp`); a heavy stun also blocks swings, throws and breaking
  pieces (`_server_can_hit`: `handle_hit`, `request_throw`,
  `request_deletion`). Client gates mirror these in `PlayerInput` /
  `_build_now`. While stunned the crosshair is replaced by `StunIndicator`
  (a ring of ticks, red for light and purple for heavy, that go grey as it
  wears off; it fades and grows in, and fades and shrinks out). After a heavy
  hit the hit-direction arc and knockback vignette are purple too
  (`HudStyle.HEAVY`, read from `stun_heavy`). Thrown
  bat hits count as light. The server refuses heavies closer together
  than 0.8 x `HEAVY_COOLDOWN`. Damage is the same for both.
- Spawn protection: nothing hits a player for `PlayerCombatNet.SPAWN_PROTECTION` (0.5 s) after
  it spawns, bats, thrown bats and other players' impulse pushes alike. Only the server
  knows it, and counts from when it sees the player at its spawn, so ping doesn't eat it.
- Teams: the host's side (peer 1) against everyone else (`SeedLayout.team_of`).
  Teammates are never hit: rays pass through them (`MeleeHitArea.find_target`),
  thrown bats skip them, and `_server_apply_hit` ignores them.
- The swing:
  - `MeleeHitArea.find_target` casts a grid of rays (`RAY_GRID`) from the
    camera through the centre-screen rectangle (`BOX_SIZE`, a fraction of
    screen height), each `RANGE` long. A ray stops at the first player or
    built piece; the nearest opponent any ray reaches is hit, if the line
    from the camera to its body axis at that height is clear of builds
    (`core_visible`: the collision cylinder is wider than the model, and its
    edge used to poke out beside a ramp while the body was behind it).
    `HitBoxOverlay` draws that rectangle's corners while the bat is held.
  - A player hit sends `handle_hit`; the server checks the sender, reach and
    that the attacker faces the target (`MeleeHitArea.server_facing_ok`, yaw
    within `SERVER_MAX_HIT_ANGLE_DEG`), that some of the target's body axis is
    visible past builds (`server_sight_ok`),
    caps the knockback at `KNOCKBACK_STRENGTH`, and sends
    `receive_knockback_rpc` to the target's OWNING peer (its synchronizer's
    authority; the player node's own authority is always 1).
  - Only when no player is hit does the swing go through the teleporter aimed at, or break the piece.
  - On the hit player, `PlayerMovement.KNOCKBACK_TIME` / `KNOCKBACK_CONTROL`
    let the push carry before input takes over again.
- Health (server-authoritative, `PlayerHealth`): a hit deals `HIT_DAMAGE`
  and its knockback is scaled `KNOCKBACK_MIN_MULTIPLIER` (1.2, full health) to `KNOCKBACK_MAX_MULTIPLIER`
  (0 health). There is no slam damage (Haiqa, 2026-12-16): a hit into a build
  deals `HIT_DAMAGE` only, in the game and the sim. The old client-reported slam (`report_slam`, PlayerMovement's
  `slam_cell`) is retired and scores nothing; removing that RPC awaits approval.
  The server broadcasts `set_health`; at 0 it resets health and sends
  `respawn_rpc` to the owning peer. `HealthBar` shows the local player's health.
- Throwing (hold F, `PlayerInput.THROW_KEY`; it takes the bat out): holding charges
  for up to `BatThrow.MAX_CHARGE_TIME` while `ArmWindup` draws the arm up
  and back and `ChargeBar` fills; releasing plays the throw and calls
  `player._throw_bat(charge)` → `request_throw`. The server checks the sender,
  that it still has the bat (`has_bat`), the direction against its yaw (same
  75° as a swing) and the launch point (`ORIGIN_SLACK`), picks the speed itself
  (`MIN_SPEED`..`MAX_SPEED`), then broadcasts `spawn_thrown_bat`. Every peer
  flies the same parabola (`ThrownBat`, child `ThrownBat` of the thrower);
  only the server's copy checks players and ends it with `end_thrown_bat`. A
  player hit goes through `_server_apply_hit` like a swing (`HIT_DAMAGE`,
  knockback the way the bat flew). A build piece hit counts as a light swing
  on it (`_server_hit_piece`: damages it, or breaks it if already damaged). In the world the bat is drawn at
  `ThrownBat.MODEL_SCALE` (a third of the held model) and vanishes
  `LINGER_TIME` (0.1 s) after it stops.
- Smoke (key E, bought, at most 2 a life):
  with the smoke out, holding left click charges like the bat throw and
  releasing throws a grenade (`request_smoke`; same arm wind-up and throw);
  right click drops one on the cell you stand in (`request_smoke_here`, the
  server uses its synced position). F always throws the bat. The server
  checks sender, heavy stun, count and direction; every peer flies the same
  `ThrownSmoke`, and the server's copy decides the landing cell
  (`SmokeThrow.landing_cell`) and broadcasts `pop_smoke`. The cloud
  (`SmokeCloud`) fills a 1.5 m cube (`SmokeThrow.CLOUD_SIZE`, `cloud_box`)
  centred on the landing cell's centre, never rotated, so its sides stay
  parallel to the cell walls. It is drawn `VISUAL_SIZE` (1.6 m), for
  `CLOUD_TIME` (12 s). It is opaque white from inside and out with flat, curved
  grey shapes in a few shades (cartoon, not realistic), and has no collision,
  so it blocks sight only, not movement, building or hits.
- Impulse grenade (key Q, bought, at most 2 a life): thrown like the smoke (left click hold/release, same strength;
  right click does nothing). Where the server's copy lands it pushes every
  player within `ImpulseThrow.RADIUS` (1 m), thrower and teammates included,
  `STRENGTH` away from the blast and up, through
  `receive_knockback_rpc`. No damage and no stun. The pushed player keeps that
  speed (`AirMomentum`, kept between `MIN_SPEED` 4.0 and `MAX_SPEED` 4.3): it never fades in the air, the keys turn it (`TURN_RATE`, never slowing it), hops carry it on, and more than `BHOP_GROUND_WINDOW` on the
  ground ends it within a few ticks. The owner knows a push came from a blast
  because `impulse_blast` arrives right after it (`player.gd _just_blasted`).
  Bat hits don't keep their speed, and one ends a flight. Every peer shows the blue
  `ImpulseBlast`; a pushed player sees a blue arc toward the blast
  (`HitFeedback.on_impulse`) and a blue knockback vignette.
- Fists: everyone has the bat, every life; after a throw `has_bat` is false (server + owning peer) until the
  next respawn or walk-off. Swings are punches and deal `PlayerHealth.FIST_DAMAGE`, with
  normal knockback, so slams matter more.
- Walking off (`WalkOff`, Haiqa, 2026-12-31: no more suicides): who falls below `RESPAWN_Y` comes back on
  the piece it last stood on, by the owning peer alone, like a teleport. Health and flag stay as they were,
  and there is no protection. The bat comes back and what was bought is handed out on top of what is left
  (Haiqa, 2027-01-01): the server sees the fall and the return in the synced height (`WalkOffWatch`, `_server_equip_more`). Only a fall with an enemy's hit behind it
  (bat, thrown bat or impulse, until it stands again after the push) leads to the spawn. When
  that piece is gone, whoever broke it, the player comes back on the nearest one: breaking the floor under
  somebody is no way to get a kill.
- Respawn (`_server_respawn`): full health and what was bought, on death or when
  the owning client reports falling below `RESPAWN_Y` after a hit (`report_fell`; the
  server checks its own `sync_position`, with `FALL_SLACK`). The client keeps
  falling until the server's `respawn_rpc` arrives.
- Tuning knobs: `MeleeHitArea.BOX_SIZE`, `RAY_GRID`, `RANGE`, `KNOCKBACK_STRENGTH`,
  `KNOCKBACK_LIFT`, `PlayerMovement.KNOCKBACK_TIME`, `KNOCKBACK_CONTROL`.
- Match rules (`MatchRules`, `PlayerMatchNet`): the two spawn floors stand
  `SeedLayout.LINE_LENGTH` cells apart along +X (41) with four mints beside the line
  (`HOST_MINTS` and the same turned half a circle) and one in the very middle, a level up (`CENTRE_MINT`), to drop onto. Each spawn floor is the middle of its team's
  `FLAG_FLOORS` (5) flag floors, a row across the arena with one empty cell between them
  (`SeedLayout.flag_cells`). None of these can be broken.
  The host spawns on the first floor, every other peer on the last (derived from
  the peer id in the node name). The server judges everything from synced positions:
  - Touching the other team's flag (on any of its flag floors, or dropped) takes it. It is one
    flag: while it is away the whole row is empty (`MatchView.row_stands`).
    Bringing it to your own spawn floor, not the rest of the row, scores (`points`, `set_points`; a team's
    score is the sum), whether or not your own flag is home.
  - A carrier who dies or is hit off drops it straight down (`resting_place`), or
    sends it home from over the void. A dropped flag goes home when its team
    touches it, after `FLAG_RETURN_TIME` (15 s), or when nothing holds it up.
  - A capture respawns everyone together; builds, credits and mints stay. The
    fifth (`CAPTURES_TO_WIN`) shows the winner for `WIN_TIME`, then
    `_server_start_match` starts over on a clean arena.
  - A match also starts when the second player joins, with `MatchRules.buy_time` to buy:
    0 for now (Haiqa is trying it), `BUY_TIME` (10 s) before.
- Respawns: whoever is killed or hit off waits `PlayerHealth.respawn_delay` (`RESPAWN_DELAY`, 2 s;
  Haiqa, 2027-01-01) with the buy screen open. A capture waits `MatchRules.capture_wait` (0, so it is instant). It restarts every player's countdown, including ones already
  running (`_server_respawn(true)`, `_respawn_round`). The server broadcasts
  `respawn_countdown` (the owner freezes, `DeathWipe` covers, the buy screen
  opens; every other peer hides the body and its collision until its synced
  position is back at its spawn, `RemotePresence`), then `_server_equip` hands
  out what was bought and `respawn_rpc` goes to the owner. The server ignores
  hits on a player waiting to respawn.
- Shop (`ShopRules`, `PlayerShopNet`): everyone starts a match with
  `START_CREDITS` (0), the bat, floors and ramps. Impulse 10, smoke 3, at
  most 2 of each grenade. Slides 8 each, at most 3 a life, used up one by one. Teleports: cross 25, ortho 25, zone 15, at most 2 of
  each, kept through deaths until the match ends. Purchases are `pending` until the next spawn and can be
  refunded till then. The bat isn't sold and returns every life (`owns_bat` is always true, but
  `set_wallet` still carries it); unused grenades and slides are lost.
  Only the owner is told its wallet. `PlayerShopNet.free_items` (tests and the
  dev smoke/replay runs) gives full grenades every life.
- Mints (`MintNetwork`): a team holds a mint while its OWN builds connect it to any
  of its flag floors. The first team to connect keeps it until its path is cut. Each
  pays every player of its team `MINT_PAY` (3) credits every `MINT_PAY_TIME` (5 / 0.75 = 6.67 s; Haiqa, 2026-12-31: 0.75 of
  the speed before), and `MINT_BRICKS` (1) with every second payment (`PAYS_PER_BRICK`). Mints are the only income in credits. Breaking builds is the only other income, in bricks.
- HUD combat feedback is read-only and client-side: `CombatWatcher` compares
  every player's health (set by the server's `set_health`) and position each
  frame. A drop on an opponent within `ATTRIBUTION_MS` of your last swing or
  throw (`PlayerInput.last_attack_ms`) counts as your hit; a jump back to full
  health is a knockout, coming back up from below `RESPAWN_Y` a fall. With
  more than two players it can credit the wrong attacker; an exact kill feed
  needs a server event (a networking change: ask first).

### Teleports
- Three pieces (`TeleportPiece`): a cross links along diagonals, an ortho along
  its row and column, a zone to the 8 cells around it. Two pieces of a TEAM link
  when either reaches the other. Nothing blocks or cuts a link (Haiqa removed those
  rules); of several pieces in one direction the nearest is the destination. The arena
  is seen from above: height makes no difference.
- With a kind in hand, the floor under the crosshair is outlined, else the one on the square in front of the
  player wherever it looks (`TeleportAim`). The connections a piece would make there show in the world and,
  fainter than real ones, on the minimap.
- With a kind in hand (keys X / V / Z), left click places one on a floor any player built
  (never a flag floor or a mint) and right click picks up your own, of any kind. The server checks the sender, stun, reach,
  stock and `TeleportWorld.can_place`. A floor with a piece can't be broken.
- None within `TeleportRules.SPAWN_BAN` (5) cells of either spawn floor, diagonals counting as one
  (Haiqa, 2026-12-31: one beside each spawn won a match in 12 s). `SpawnBanMarks` puts a small X on each
  of those squares, on the floor built there (stronger) or in the air (faint).
- An opponent can always capture a piece (Haiqa, 2026-12-31): holding R (`PlayerInput.CAPTURE_KEY`) within
  `CAPTURE_REACH` (1.5 m) for `CAPTURE_TIME` (3 s) makes it theirs, to use and to pick up. Letting go,
  leaving, a stun or a death starts it over. The client only sends whether the key is down; the server
  decides from the synced position. Every peer counts along (`capture_cell`, `capture_time`) to show it.
  By capturing, a player can own more than the shop's limit.
- Walking over a linked tile does nothing. Hitting its floor with the bat, light or heavy, moves the player at
  once to the linked piece most in line with its look, seen from above (`TeleportStep.hit`, from
  `perform_attack_attempt`). The reach is that of breaking (`MeleeHitArea.BREAK_RANGE`), from on it, beside it
  or the air. A swing that hits a player never teleports; fists and thrown bats don't either, so whoever threw
  the bat can't teleport until the next spawn. Height over the piece (at least standing on it), velocity, flight
  and bhop carry on. No RPC is involved: the owning peer moves its own player, and the others snap it instead
  of gliding (`TeleportWorld.link_near`).

### Movement
- Bunny hops: 5 in a row (`BHOP_MAX_HOPS`) reach the top speed, 3.82 m/s (8.55 mph). Any bat or fist hit ends
  the streak (`PlayerMovement.start_knockback`; Haiqa, 2027-01-01).
- Slide (`SlideMove`, bought): Ctrl on the ground, 2.5 m at 10 m/s, 2 s cooldown; each uses up one.
- The view widens with speed on a spring (`SpeedFov`), never in a jump. In an
  impulse flight steering turns the speed and never lowers it. Losing that speed
  (a wall, a bat hit, staying on the ground) also ends the hop streak.
- The player's body is still a `CharacterBody3D` (its collider is what hit rays
  find), but it never calls `move_and_slide`: `GridBody` moves it with fixed grid
  rules read from `BuildWorld.registry` (see the top of `player/grid_body.gd`).
  Ground is `PlayerMovement.on_floor()`, not `is_on_floor()`. Ramps are 0.1 m
  slabs, so a body can walk a little way under a ramp's high end. Pieces only:
  other colliders (a test's StaticBody3D) are not walls.
- The compiled sim copies `GridBody`.

### Collision layers
- Players: layer bit 4. Buildables: layer bit 8.
- `BuildRayCast` masks 8 (and is also used for attacks).
- `AttackRayCast` masks 4 (unused).
- Viewmodel items render on layer 16, which the world camera does not draw.

### Gotchas
- Summer 1.0 runs its preview with untyped scripts of its own, under this project's settings. So
  `untyped_declaration` must stay a warning (1) in `project.godot`: as an error (2) the preview loads
  forever. `tools/check_scripts_compile.gd` makes it an error for our scripts only.
- Movement reads raw keycodes. The only input actions are `attack`, `floor`,
  `ramp` and `ui_accept`. Building is on mouse buttons only: floor = mouse
  button 8, ramp = middle mouse (the replay driver presses the same).
- `playback_path` syncs by node name only, so new states must exist in the
  `StateMachine` on all peers.
- Below y = -10 the player is back where it stood, or after an enemy's hit at its spawn, at full health
  with the bat (after the server answers its fall report).
- Known errors in a host + client run (pre-existing; fixing them is a networking
  change, so ask first):
  - "MultiplayerSynchronizer ... unable to process the pending spawn", because
    sync authority is set in `_ready` instead of `_enter_tree`.
- Health gaps: a hit player's client can skip reporting its own slam (it only
  loses damage it would have taken); a client joining late sees other players
  at full health until their next change. A client could fake a fall to heal, or claim it
  walked off when it was hit off, since it owns its own position (like any movement cheat).
- Match gaps: when a player leaves, its flag goes home but its teleport pieces stay
  until the next match; a third player shares the client's spawn end. Someone joining a
  running match sees the starting build price until the next one (the server still charges
  the real price): sending them the clock needs a networking change.
- The bot (`bot/`) is not in the menu or the exported game: it needs Python and this repo. It joins as an
  ordinary second player in a game of its own (`bot_player/`), so it needs no networking code. It can't see
  that an opponent is charging a throw, as no other player is told. The older bots were removed on 2026-12-31.
- Smoke gaps: a client joining late doesn't see clouds already up. The smoke
  doesn't stop melee targeting, so the hit-box corners still turn red at an
  opponent inside a cloud.
- Throw gaps: a client joining late doesn't see bats already in flight. A
  client's copy of a bat can pass through a player for a moment before the
  server's `end_thrown_bat` puts it back where it hit.
- Other known networking gaps: knockback is applied on the hit player's own
  client (it owns its movement), the exact hit area is checked only by the
  attacker (the server checks reach and facing), and the 0.15 s ground time before building is
  only checked on the client.
- The smoke run (`--smoke-build`) builds and breaks a piece on host (before the
  client joins) and client, then fails if their worlds differ. `--smoke-hit`
  has the host hit the client's player and fails if the client isn't knocked back;
  then the client throws its bat at the host, and the run fails unless the host
  sees the bat and takes the hit and the client ends up with fists. Then the
  client throws a smoke and drops one; both peers must list the same clouds.
  Last, both meet at line floor 10 and the client throws an impulse grenade at
  the host's feet: the host must be pushed and keep its health.
