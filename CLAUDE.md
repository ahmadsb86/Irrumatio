# CLAUDE.md

Guidance for working in this repository.

## What this project is

A multiplayer, first-person **melee combat + building** game built in **Godot 4.6**
(internal project name `Attemp01`, repo folder `Irrumatio`).

**Game vision:** Two players (or teams) spawn at opposite ends of an open arena and
race to reach the other side to score points. Along the way they fight in melee and
can **build floors and ramps** to traverse terrain and gain position. The current code
is an early prototype focused on the core loop: networked movement, building, and
melee knockback.

Renderer is `gl_compatibility` (Mobile preset). Multiplayer uses **ENet** with a
**server-authoritative** model.

## How to run

- Open the project in the Godot 4.6 editor and run. The main scene is `Main.tscn`.
- In the in-game menu, enter a port (default `9999`) and click **HOST** or **JOIN**
  (`Join` connects to `localhost`). See `main.gd`.
- To test multiplayer locally, run multiple instances (Debug > Run Multiple Instances
  in the editor): one hosts, the others join.

There is no automated build/test tooling — this is a pure Godot project edited and run
through the editor.

## Architecture

### Networking & authority
- `main.gd` (on `Main.tscn`) owns the `ENetMultiplayerPeer`, the host/join menu, and
  spawns one `player.tscn` per peer via `add_player_character(id)`. The player node is
  **named after the peer id** (`character.name = str(id)`).
- `Main.tscn` has a `MultiplayerSpawner` (spawns `player.tscn`) so player instances
  replicate to all peers.
- Each player's `MultiplayerSynchronizer` authority is set from its node name:
  `synchronizer.set_multiplayer_authority(str(name).to_int())` in `player.gd::_ready()`.
  So the peer that owns a player drives its input/physics; everyone else interpolates.
- **The server (peer 1) is authoritative** for all gameplay-affecting actions
  (building, deletion, hits, knockback). Clients send `rpc_id(1, ...)` *requests*; the
  server validates (distance/reach checks) and then broadcasts the result via an
  `authority`/`call_local` RPC.

### The player (`player.gd` — the bulk of the logic)
`player.tscn` root is a `CharacterBody3D` (script `player.gd`) with children:
- `Dummy` — instance of `PlayerVisuals.tscn` (the character mesh + `AnimationTree`/
  `AnimationPlayer`). Hidden for the local authority (you don't see your own body).
- `CollisionShape3D` — a cylinder.
- `GroundCast` (`RayCast3D`) — short downward ray for ground/build queries.
- `Camera3D` — first-person camera; `current` only for the local authority. Children:
  - `BuildRayCast` (mask = buildables) — used for placing/deleting and **also for
    attacks** (`perform_attack_attempt()` reads `build_ray`).
  - `AttackRayCast` (mask = players) — present in the scene but **not referenced by the
    script** currently.
- `MultiplayerSynchronizer` — replicates the synced `@export` vars (see below).
- `HUD` (`CanvasLayer`) — contains a `SubViewport` rendering a separate `HandCam`
  camera + `Rig_Medium` arm rig (the first-person viewmodel / hands), plus a crosshair
  `CenterContainer`. Shown only for the local authority.

`_physics_process` branches on authority:
- **Authority:** `_handle_authority_physics()` (custom movement) + `_update_animations()`.
- **Remote:** `_handle_remote_interpolation()` (dead-reckoning + lerp toward synced
  pose) + `_sync_remote_animations()`.

Synced state (`@export`, configured in the `SceneReplicationConfig` on the
synchronizer): `sync_position`, `sync_velocity`, `sync_rotation`, `playback_path`
(the current animation state-machine node name).

### Movement (custom, in `_handle_authority_physics`)
- Input is read by **direct key polling** (`Input.is_key_pressed(KEY_W/A/S/D)`),
  not input actions, except jump (`ui_accept`).
- Custom gravity constant `GRAVITY = 15` (does not use Godot's project gravity).
- Has a **slide** mechanic (Ctrl while moving on floor): higher speed, lower friction,
  time-limited by `slide_max_time`.
- Mouse look in `_input()` (only for the authority); Esc toggles mouse capture.

### Building system
This is the most involved part. Buildable pieces are `floor.tscn` (`class_name Floor`)
and `Ramp.tscn` (`class_name Ramp`), both `StaticBody3D` in the `buildable` group,
built from CSG-baked meshes.

- **Grid:** pieces snap to **integer coordinates**. `building_registry` (a
  `Dictionary` on each player, `Vector3 -> String`) tracks occupancy. Floors store
  `"floor"`; ramps store `"ramp:x,y,z"` encoding the ramp's pointing direction.
- `Ramp.get_pointing()` derives the ramp's facing `Vector3` from its `rotation.y`.
  `spawn_ramp()` does the inverse (direction → `rotation.y`).
- **Placement flow:** client presses the `floor` / `ramp` input action →
  `attempt_floor()` / `attempt_ramp()` compute a snapped `spawn_pos` (and direction for
  ramps) from the build raycast hit (or the ground under the player as a fallback) →
  check `is_buildable_at_location()` against the registry → `request_floor`/
  `request_ramp` `rpc_id(1, ...)` → server reach-checks (`SERVER_REACH + 2.0`) →
  `spawn_floor`/`spawn_ramp` broadcast to all peers, which instantiate the piece, add
  it to the `buildable` group, and update their registry.
- **Deletion:** attacking a `buildable` target calls `request_deletion` → server
  validates reach → `delete_node` broadcasts removal + erases from registry.
- **Prebuilt level:** `player.gd::_ready()` currently hard-codes a large
  `building_registry` of floors/ramps that the server spawns on start (a prototype
  test course). `print_building_registry()` (press **P**) dumps the current registry
  as copy-pasteable code — that's how the hard-coded course was authored.

### Combat
- `attack` input → if `can_attack`, plays the viewmodel `slice` animation, runs
  `perform_attack_attempt()`, then locks attacking for 0.5s.
- `perform_attack_attempt()` uses the build raycast: if it hits a `buildable`, it
  deletes it; if it hits a `CharacterBody3D` with `receive_knockback_rpc`, it sends
  `handle_hit.rpc_id(1, ...)`.
- Server validates distance (`SERVER_REACH = 4.5`) in `handle_hit`, then applies
  knockback to the target's authority via `receive_knockback_rpc` and spawns
  `HitParticles.tscn` for everyone via `play_hit_effects`.
- There is no health/scoring yet — combat is currently knockback-only.

### Collision layers (by `collision_layer`/`collision_mask` bit values)
- **Players** = layer bit `4` (the player body's `collision_layer = 4`).
- **Buildables** (floor/ramp) = layer bit `8`.
- `BuildRayCast` masks `8` (buildables); `AttackRayCast` masks `4` (players).
- Player body `collision_mask = 15` (collides with everything 1–4).

## Files

```
Main.tscn / main.gd          Entry scene: menu, ENet host/join, player spawning
player.tscn / player.gd      The player: movement, building, combat, networking (core logic)
PlayerVisuals.tscn           Character mesh + AnimationTree/Player (instanced as "Dummy")
multiplayer_synchronizer.gd  Trivial subclass of MultiplayerSynchronizer
floor.tscn / floor.gd        Buildable floor piece (class_name Floor)
Ramp.tscn / ramp.gd          Buildable ramp piece (class_name Ramp, get_pointing())
HitParticles.tscn / hit_particles.gd   One-shot hit VFX that self-frees
BatModel.tscn                Melee weapon model (Assets/Objects/Bat.gltf)
Assets/                      Characters, animations (KayKit-style Rig_Medium .glb), textures
addons/customizableCrosshair Crosshair plugin used in the HUD
addons/kenney_prototype_textures   Prototype grid textures
```

## Conventions & gotchas

- **Server-authoritative pattern:** any new gameplay action that affects shared state
  must follow request → server validate (incl. a reach/distance check) → broadcast.
  Don't let clients mutate `building_registry` or spawn pieces directly outside this
  flow.
- Buildables live in the `buildable` global group; gameplay code identifies them with
  `is_in_group("buildable")` or `is Floor` / `is Ramp`.
- The building math assumes an **integer grid** — preserve snapping when editing
  `attempt_floor`/`attempt_ramp`/`spawn_*`.
- Movement reads raw keycodes rather than input actions; only `attack`, `floor`,
  `ramp`, and `ui_accept` are defined as input actions/mappings.
- Animation state is networked by name only via `playback_path`; remote players just
  `travel()` to the synced node, so new animation states must exist in the
  `StateMachine` on all peers.
- Known loose ends in the prototype: `AttackRayCast` is unused (attacks reuse
  `BuildRayCast`), the large hard-coded `building_registry` in `_ready()` is test
  scaffolding, and `start_debug_knockback_timer()` in `main.gd` is debug-only/disabled.
