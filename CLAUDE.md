# CLAUDE.md

Guidance for AI agents (and humans) working in this repository. Read the
**Rules** section before changing anything.

## What this project is

A multiplayer, first-person **melee combat + building** game (internal name
`Attemp01`, repo `Irrumatio`). It runs on **Summer Engine** (a Godot 4.7 fork) and
still opens in stock Godot 4.6+.

**Vision:** two players or teams spawn at opposite ends of an arena and race to
the other side to score. On the way they fight in melee and build floors and
ramps to cross terrain and gain position. The current code is a prototype of
the core loop: networked movement, building and melee knockback.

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
- In the menu, enter a port (default `9999`) and click **HOST** or **JOIN**
  (Join connects to `localhost`).
- Local multiplayer: run two instances. One hosts and the other joins.
- Host + client together: `tools/run_host_client.ps1` (main.gd accepts dev flags
  `--host`, `--join`, `--port=N`, `--smoke-seconds=N` after `--`).
- Agent skills: Godot skills from awesome-gamedev-agent-skills are stored in
  `agent-skills/`, outside `.claude/skills/`, so they are never loaded by default.
  See rule 6 before using one.
- Agent playtest recipe (Summer MCP):
  1. `summer_play {mode: offscreen, instance: tN}`.
  2. `summer_runtime_call /root/Main _on_host_pressed`.
  3. The player is `/root/Main/1`.
  4. Send raw `InputEventMouseButton` events for build/attack (floor = button 8,
     ramp = 3, attack = 1; throw = 2, pressed then released). Keys use `type: key`.

## Architecture

### Networking and authority
- `main.gd` owns the `ENetMultiplayerPeer` and the host/join menu. It spawns one
  `player.tscn` per peer via `add_player_character(id)`; the node is **named after
  the peer id**.
- `Main.tscn` has a `MultiplayerSpawner` for `player.tscn`.
- Each player's `MultiplayerSynchronizer` authority is set from its node name in
  `player.gd::_ready()`. The owning peer drives input and physics, and everyone else
  interpolates. (Known: setting this in `_ready` triggers an engine error about
  pending spawns. Fixing it is a networking change, so ask first.)
- Synced state: `sync_position`, `sync_velocity`, `sync_rotation`,
  `playback_path`.

### Files

```
Main.tscn / main.gd            Entry scene: menu, ENet host/join, player spawning   [NETWORK]
player.tscn / player.gd        Player root: authority setup, synced state, combat RPCs [NETWORK]
                               (hits, throws, knockback, health, slams, respawn)
player_build_net.gd            PlayerBuildNet, Player's base class: building RPCs   [NETWORK]
                               (build requests, spawn, deletion, world snapshot, training shuffle)
player/player_movement.gd      PlayerMovement: walk, slide, bhop, drift, jump, FOV   [owner only]
player/player_input.gd         PlayerInput: mouse look, item keys, build/attack buttons [owner only]
player/player_animation.gd     PlayerAnimation: body animation state, remote smoothing
player/player_hud.gd           PlayerHud: builds/updates the HUD pieces below          [owner only]
player/player_score.gd         PlayerScore: pure rule for standing on the opponent's spawn floor
player/hud/match_hud.gd        MatchHud: score, builds left, respawn countdown [owner only]
player/player_health.gd        PlayerHealth: health, damage + slam rules (server decides)
player/health_bar.gd           HealthBar: health number, segmented bar + knockback x  [owner only]
player/charge_bar.gd           ChargeBar: throw charge under the crosshair while charging [owner only]
player/debug_hud.gd            DebugHud: top-left FPS / ping / player count          [owner only]
player/hud/hud_style.gd        HudStyle: shared HUD font, colours, panels, labels    [owner only]
player/hud/icon_renderer.gd    IconRenderer: renders a model once into an icon texture [owner only]
player/hud/hotbar.gd           Hotbar: item slots (bat/fists, build tool) + toast    [owner only]
player/hud/speedometer.gd      Speedometer: speed bar + bhop streak                  [owner only]
player/hud/combat_watcher.gd   CombatWatcher: hits/knockouts/falls/joins from synced health [owner only]
player/hud/hit_feedback.gd     HitFeedback: hit markers, damage numbers, hit direction [owner only]
player/hud/combat_feed.gd      CombatFeed: top-right feed (knockouts, falls, joins)  [owner only]
player/hud/ko_banner.gd        KoBanner: "KO" diamond + name when you knock someone out [owner only]
player/hud/death_wipe.gd       DeathWipe: black wipe down for the respawn countdown, wipe away [owner only]
player/held_items.gd           HeldItems: bat (or fists) + build tool in the viewmodel hand [owner only]
player/arm_windup.gd           ArmWindup: draws the viewmodel arm back while a throw charges [owner only]
player/bat_throw.gd            BatThrow: throw rules (charge, launch speed, server checks, knockback)
player/thrown_bat.gd           ThrownBat: a flying bat on every peer; the server's copy finds hits
player/melee_hit_area.gd       MeleeHitArea: bat hit area (centre-screen box), knockback [owner only]
player/hit_box_overlay.gd      HitBoxOverlay: hit box corners (red, with the crosshair, when an opponent is in reach) [owner only]
player/knockback_vignette.gd   KnockbackVignette: red screen edges while knocked back [owner only]
player/debug_knockback.gd      DebugKnockback: K pushes you back (debug builds, no RPC) [owner only]
building/build_controller.gd   BuildController: build ray targeting + preview         [owner only]
building/placement_rules.gd    PlacementRules: pure placement maths (connection rules)
building/aim_geometry.gd       AimGeometry: piece surfaces + ray/segment distance maths
building/build_preview.gd      BuildPreview: white outline of the next piece          [owner only]
building/build_world.gd        BuildWorld: the shared registry + piece nodes (one per machine)
building/build_fx.gd           BuildFx: visual pop-in / break-away of pieces (every peer, no RPC)
building/seed_layout.gd        SeedLayout: the line of floors, spawn cells/positions per peer id
floor.tscn / floor.gd          Buildable floor (class_name Floor)
Ramp.tscn / ramp.gd            Buildable ramp (class_name Ramp, get_pointing())
Items/*.tscn                   Simple held-item models (render layer 16)
tests/test_runner.gd           Headless tests (placement, server checks, line, spawns, scoring, quota)
tests/test_arena.gd            TestArena: the old arena, kept as the fixture most tests aim at
tests/build_sync_tests.gd      Shared build world, cell naming, snapshot, sender checks
tests/placement_rules_tests.gd PlacementRules on hand-made registries (incl. crosshair sweep)
tests/combat_tests.gd          Bat hit area, knockback, hits never break builds
tests/health_tests.gd          Health, knockback scaling, slams, death + respawn
tests/throw_tests.gd           Bat throw, thrown-bat hits, fists, fall respawn
tools/verify.ps1               Runs every check; tools/run_host_client.ps1 host + client
tools/play_vs_ai.ps1           You host in a window; the trained AI joins headless
ai/ai_pilot.gd                 AiPilot: --ai=genome.json flags; lets the AI play this peer's player [owner only]
ai/ai_senses.gd                AiSenses: the AI's inputs (all builds; opponent only in line of sight) [owner only]
ai/ai_brain.gd                 AiBrain: the genome's neural network (pure maths)
ai/ai_actions.gd               AiActions: network outputs -> the normal input events   [owner only]
ai/ai_match_stats.gd           AiMatchStats: one match's result for the trainer        [owner only]
ai/ai_shaping.gd               AiShaping: near-cliff and looking-at-opponent checks (rewards)
building/world_shuffle.gd      WorldShuffle: training's random piece removal + connected add (pure)
tests/ai_tests.gd              AI brain maths, side view, line of sight, real key presses
training/train.py              Genetic algorithm + self-play trainer (Python, numpy)
training/match.py              Runs one headless host + client match between two genomes
training/genome.py             Genome layout (must match AiSenses / AiActions) and GA operators
HitParticles.tscn              One-shot hit VFX (hit_particles.gd adds sparks, ring, flash)
PlayerVisuals.tscn             Character mesh + AnimationTree (instanced as "Dummy")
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
  build button is held, only the hold's first piece may be inferred; later ones
  must be on the crosshair. The camera's own cell is skipped. Ramps always rise the way the player's body faces (yaw snapped to
  the grid). Nothing valid on the ray = nothing built. On top of the rules, a
  separate client check (`PlacementRules.ramp_behind`, in `BuildController.placement_for`)
  refuses a ramp whose centre is behind the player's feet, so holding the ramp
  button on a fresh ramp never drops one behind you. `player._build_now`
  sends `request_floor` / `request_ramp` (in `player_build_net.gd`) via `rpc_id(1)`.
- Server: sender owns the player node, reach check (`SERVER_REACH + 2.0`),
  `PlacementRules.is_allowed` (cell free + original connection rules), then
  `spawn_floor` / `spawn_ramp` broadcast to everyone.
- Deletion: swinging the bat at a buildable (`MeleeHitArea.find_piece_cell`, a
  crosshair ray `BREAK_RANGE` long, longer than the build ray; player hits keep
  `RANGE`) sends `request_deletion(cell)`. The
  server checks sender and reach, then `delete_piece(cell)` broadcasts.
- While the build tool is held, `BuildPreview` outlines the last piece type at
  exactly the spot a press would build. No building while airborne or until the player has stood on the ground for 0.15 s (`GROUND_TIME_TO_BUILD`)
  (`placement_for` requires `is_on_floor()`). Floor/ramp keys build instantly; primary click with the build tool builds the
  last piece type. Press **P** to print the current registry (to update `SeedLayout`).

### Combat
- With the bat, `attack` plays `slice` and calls `perform_attack_attempt()`:
  - `MeleeHitArea.find_target` casts a grid of rays (`RAY_GRID`) from the
    camera through the centre-screen rectangle (`BOX_SIZE`, a fraction of
    screen height), each `RANGE` long. A ray stops at the first player or
    built piece; the nearest opponent any ray reaches is hit.
    `HitBoxOverlay` draws that rectangle's corners while the bat is held.
  - A player hit sends `handle_hit`; the server checks the sender, reach and
    that the attacker faces the target (`MeleeHitArea.server_facing_ok`, yaw
    within `SERVER_MAX_HIT_ANGLE_DEG`),
    caps the knockback at `KNOCKBACK_STRENGTH`, and sends
    `receive_knockback_rpc` to the target's OWNING peer (its synchronizer's
    authority; the player node's own authority is always 1).
  - Only when no player is hit does the swing break the piece aimed at.
  - On the hit player, `PlayerMovement.KNOCKBACK_TIME` / `KNOCKBACK_CONTROL`
    let the push carry before input takes over again.
- Health (server-authoritative, `PlayerHealth`): a hit deals `HIT_DAMAGE`
  and its knockback is scaled 1x (full health) to `KNOCKBACK_MAX_MULTIPLIER`
  (0 health). The server records where the knockback started. If the hit
  player's own client sees them slam into a build (a side or underside, not a
  walkable top) it sends `report_slam(cell)`; the server scores it once, within
  `SLAM_WINDOW` of a hit, near that piece, for `SLAM_MAX_DAMAGE` falling off
  linearly to 0 at `SLAM_FALLOFF_DISTANCE` from where the knockback started.
  The server broadcasts `set_health`; at 0 it resets health and sends
  `respawn_rpc` to the owning peer. `HealthBar` shows the local player's health.
- Throwing (right mouse, `PlayerInput.THROW_BUTTON`, bat held): holding charges
  for up to `BatThrow.MAX_CHARGE_TIME` while `ArmWindup` (a `SkeletonModifier3D`
  on the hand skeleton, turning bones about view-space axes) swings the arm up
  and back while `ChargeBar` fills; releasing plays `slice` and calls
  `player._throw_bat(charge)` → `request_throw`. The server checks the sender,
  that it still has the bat (`has_bat`), the direction against its yaw (same
  75° as a swing) and the launch point (`ORIGIN_SLACK`), picks the speed itself
  (`MIN_SPEED`..`MAX_SPEED`), then broadcasts `spawn_thrown_bat`. Every peer
  flies the same parabola (`ThrownBat`, child `ThrownBat` of the thrower);
  only the server's copy checks players and ends it with `end_thrown_bat`. A
  player hit goes through `_server_apply_hit` like a swing (`HIT_DAMAGE`,
  knockback the way the bat flew). In the world the bat is drawn at
  `ThrownBat.MODEL_SCALE` (a third of the held model) and vanishes
  `LINGER_TIME` (0.1 s) after it stops.
- Fists: after a throw `has_bat` is false (server + owning peer) until the
  next respawn. Swings play `punch` and deal `PlayerHealth.FIST_DAMAGE`, with
  normal knockback, so slams matter more.
- Respawn (`_server_respawn`): full health and the bat back, on death or when
  the owning client reports falling below `RESPAWN_Y` (`report_fell`; the
  server checks its own `sync_position`, with `FALL_SLACK`). The client keeps
  falling until the server's `respawn_rpc` arrives.
- Tuning knobs: `MeleeHitArea.BOX_SIZE`, `RAY_GRID`, `RANGE`, `KNOCKBACK_STRENGTH`,
  `KNOCKBACK_LIFT`, `PlayerMovement.KNOCKBACK_TIME`, `KNOCKBACK_CONTROL`.
- Match rules: the arena is one straight line of `SeedLayout.LINE_LENGTH`
  floors along +X. The host spawns on the first floor, every other peer on the
  last (derived from the peer id in the node name, so no RPC assigns it). The
  server (`player.gd::_server_check_score`) gives a point when a player's synced
  position stands on the opponent's spawn floor (`PlayerScore`), shares it with
  `set_points`, and respawns the scorer. Every respawn (death, fall, score)
  waits `PlayerHealth.RESPAWN_DELAY` (3 s): the server broadcasts `respawn_countdown`
  (the owner freezes, `DeathWipe` covers and `MatchHud` counts down; every other
  peer hides the body and its collision until its synced position is back at its
  spawn, `SPAWN_NEAR` / `SHOW_TIMEOUT`), then sends `respawn_rpc` to the owner.
  The server ignores hits on a player waiting to respawn.
- Build quota: at most `BuildWorld.BUILD_QUOTA` player-built pieces per player
  exist at once (`BuildWorld.owners`, set by the spawn RPCs); the starting line doesn't count. The server refuses
  builds past it; breaking any player-built piece, yours or an opponent's, gives the
  breaker a slot (so you can hold more than the quota). Spawn floors can't be broken.
  `MatchHud` shows the slots left.
- HUD combat feedback is read-only and client-side: `CombatWatcher` compares
  every player's health (set by the server's `set_health`) and position each
  frame. A drop on an opponent within `ATTRIBUTION_MS` of your last swing or
  throw (`PlayerInput.last_attack_ms`) counts as your hit; a jump back to full
  health is a knockout, coming back up from below `RESPAWN_Y` a fall. With
  more than two players it can credit the wrong attacker; an exact kill feed
  needs a server event (a networking change: ask first).

### AI opponent (training)
- The AI plays through the normal game: `main.gd` adds an `AiPilot` when launched
  with `--ai=<genome.json>` (after `--`). It presses the same keys, actions and
  mouse buttons a person does (`AiActions`, via `Input.parse_input_event`) and
  sets look rotation directly (headless has no captured mouse). It sends no RPCs
  and changes no networking: a training match is a real `--host` + `--join` pair.
- Arena shuffle (training only, host's `--ai-shuffle=1`): every 8-15 game
  seconds `AiPilot` asks `PlayerBuildNet.server_shuffle_world` (server only) to
  remove one random piece (never a spawn floor or a piece a player stands on)
  and add one connected floor or ramp (`WorldShuffle`), broadcast with the
  `world_shuffle` RPC. Shuffled-in pieces have no owner (no quota, not counted
  as anyone's build). Normal play never calls it.
- Inputs (`AiSenses`, `INPUT_SIZE` 233): own state, every build (a grid around
  the AI plus a per-column count over the whole line), and the opponent only
  while an eye-to-eye ray (`SIGHT_MASK` = buildables) is clear; when hidden, its
  last seen spot and how long ago. Everything is in "side" coordinates (the
  non-host's view is turned 180 degrees) so one genome plays either end.
- Outputs (`AiActions.Out`, 10): forward, strafe, jump, turn, pitch, attack,
  throw, item, floor, ramp. The brain decides 15 times per game second.
- `training/train.py` runs the genetic algorithm: population matches, hall of
  fame matches, matches against a fixed walk-and-swing bot; fitness weights are
  the `W_*` constants in `training/train.py` (stats from `AiMatchStats`, cliff and
  look checks in `AiShaping`); elitism + tournament selection, per-neuron
  crossover, Gaussian mutation. `--ai-speed=K` multiplies `time_scale` and the
  physics tick rate together, so each step is the same size and the game plays
  the same, just faster. Changing `AiSenses` / `AiActions` sizes breaks old
  genomes: update `training/genome.py` to match and retrain.

### Collision layers
- Players: layer bit 4. Buildables: layer bit 8.
- `BuildRayCast` masks 8 (and is also used for attacks).
- `AttackRayCast` masks 4 (unused).
- Viewmodel items render on layer 16, which the world camera does not draw.

### Gotchas
- Movement reads raw keycodes. The only input actions are `attack`, `floor`,
  `ramp` and `ui_accept`.
- Animation state syncs by node name only, so new states must exist in the
  `StateMachine` on all peers.
- Below y = -10 the player respawns at (0, 1, 0), at full health with the bat
  (after the server answers its fall report).
- Known errors in a host + client run (pre-existing; fixing them is a networking
  change, so ask first):
  - "MultiplayerSynchronizer ... unable to process the pending spawn", because
    sync authority is set in `_ready` instead of `_enter_tree`.
- Health gaps: a hit player's client can skip reporting its own slam (it only
  loses damage it would have taken); a client joining late sees other players
  at full health until their next change. A client could fake a fall to heal,
  since it owns its own position (like any movement cheat).
- Match gaps: a client joining late sees scores at 0 until the next point, and the
  join snapshot carries no piece owners (those pieces use nobody's quota); a
  third player would share the client's spawn end.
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
  sees the bat and takes the hit and the client ends up with fists.
