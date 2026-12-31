# sim: headless match simulator

## The compiled sim (sim/cpp, sim/native.py)

The sim training uses: C++ on the CPU, one match per thread (OpenMP), the
whole tick in one compiled call. It plays the game as it is now: a match from
its first buy to the third capture, with flags, mints, credits and bricks, build
prices, the shop, teleports, walls and wall runs, slides, bunny hops, impulse
flights, drag building, buffered swings and spawn protection. It is a line for
line port with the game's float32 / float64 roundings, and the body's yaw as the
game holds it (Node3D.rotate_y accumulating a float32 basis).

```
python -m sim.native                                  # build (MSYS2 UCRT g++; also automatic)
python -m sim.roundtrip                               # the sim against the real game
python -m sim.roundtrip --kinds fight walls --clips 20 --seed 5
python -m sim.bench --native --envs 1024 4096         # throughput
```

`NativeMatch(envs)` is a real match. `respawn_delay` and `buy_time` are the
game's two waits (0 now). `slots` is how many pieces fit: builds are limited by
bricks only, so give 512 or more (`near_overflow` counts pieces that didn't fit).
`line=True` is the old line with the full loadout and free builds, for the old
macro bot, which also calls `set_bhop(False)`.

State lives in numpy arrays shared with the C++ (`IRR_FIELDS` in
`sim/cpp/irr.h`); `NativeMatch` shows them with `Match`'s field names as CPU
torch tensors, so code written for `Match` reads it unchanged. Writing `yaw`
from Python resets the body's basis like `rotation.y = yaw`; writing world
slots directly needs `m.world.reindex()`.

### The round trip

`scenarios.py` makes the clips: small scripted players play each part of the
game in the sim, and their key presses are kept. The game replays them headless
(`replay/`), and every tick is compared: both bodies, flags, mints, purses,
items, timers, pieces with their builders, clouds and teleports. Counted things
must be equal and positions within a millimetre. It prints how often each thing
happened, so a mechanic no clip reaches shows up. `--replay N` plays clip N of
the same list again with more detail. A new rule needs its field in
`ReplayRecorder` and `NativeMatch.rows`, and a clip that uses it.

What it can't show, since a replay is one process with no network:

- The sim is a match without ping, with one drawn frame per physics tick. In real
  play, a click lands between ticks and a joined player's requests arrive late.
- An open shop screen blocks the other keys in the game; the sim lets a player buy
  and move in the same tick.

Everything else should be equal to the last digit, except hits on ramps and walls by
rays and long fights, where the last digit can differ (at most 0.06 mm in 73 minutes).

| File | What |
|---|---|
| irr.h | constants, the state layout, every part's functions |
| world.cpp | piece slots, cell index, registry order |
| grid_body.cpp, movement.cpp, jump_assist.cpp, walls.cpp | GridBody, PlayerMovement and its parts, the walls, the yaw basis |
| geom.cpp | camera, piece and player ray casts |
| building*.cpp, combat*.cpp, bat.cpp | placement, swings, bat throws |
| hand.cpp | items in hand, the shop, build prices, what a life starts with |
| flags.cpp | flags, captures, mints, a match's start and end |
| teleport.cpp | placing, picking up, links, stepping through |
| items.cpp, sight.cpp | grenades and clouds, line of sight and memory |
| match.cpp, api.cpp | the tick, the C interface |
| rl/, fb/ | the macro bot's and the free bot's planners and observations |

## The PyTorch sim (old)

It plays the rules of December 16 and is no longer compared with the game.

A batched PyTorch copy of an Irrumatio match: thousands of matches step at
once on the GPU (or CPU).

## What it covers

The sim covers walking, jumping, gravity and falling, crosshair building (real
placement rules, reach, quota), breaking, bat swings (hit rays, reach, facing,
knockback scaled by health), light and heavy swings (cooldowns, the 0.5 s
stun, damaged builds: a light hit marks a piece, a second or a heavy one
breaks it), smoke and impulse grenades (charge, flight, landing cell, 1.5 m
clouds, the impulse push), slams, damage, respawn delays and scoring.
`sight.py` is what each player can see of the other (past builds and smoke)
and a memory of where it was last seen, for the bot.
There is no slam damage: a hit into a build deals the hit's damage only (the
`slams` counter stays, always 0). Build points: 45 per player out of 90; a build costs 1 on the line's layer and
the next, 2 on the two above, and so on; breaking one gives the breaker its cost.
Physics runs at 165 Hz and is a port of Godot's `move_and_slide` and motion test
(`body.py`, `collide.py`). Contacts are a port of GodotPhysics3D's
box-vs-cylinder separating-axis test (`sat.py`): the same axes in the same
order, the same margins, and its octagon clip when a cap rests on a face (so
`on_floor` flips at a floor edge on the same tick as the game). Floors are
boxes and ramps are boxes tilted 45 degrees, as in `floor.tscn` / `Ramp.tscn`.

Left out: bat throwing, fists, bunny-hop, slide, drift.

## Running

From the repo root:

```
python -m sim.bench --envs 4096 16384                   # throughput
```

## Known differences

- **Threshold timing**: positions agree to well under 1 cm, but an event that
  fires on a threshold (falling below y = -10, say) can fire one tick apart
  when the two are a few millimetres either side of it.
- **Swept test at ramp ends**: the cast (how far a move goes before touching)
  treats a ramp's 10 cm end caps as vertical; the game's box tilts them.
- **Placement ties**: when two candidate cells are almost equally close to the
  crosshair, the sim picks by distance then along-ray order. The game scans
  them in sequence.
- **Nearby pieces only**: physics looks at the 8 pieces nearest each body and
  building at the 32 nearest the camera. `Match.near_overflow` counts the ticks
  where more pieces were in range than that.

## Speed

`Match(envs, device="cuda")`, then `fast.enable()` to fuse the contact
kernels with Triton (`pip install "triton-windows<3.8"`; the first steps
compile for about a minute). On an RTX 3060, 16k envs run about 108k env-steps/s
(650 matches at real-time speed); unfused about 35k. Add `--compile` to `bench`. `graph.GraphStep`
replays a step as one CUDA graph with identical results, but doesn't help yet.

## Files

| File | What |
|---|---|
| config.py | every constant, with the game file it comes from |
| world.py | pieces per env (slots, registry order, quota) |
| sat.py | Godot's box-vs-cylinder SAT, piece boxes |
| collide.py, body.py | contacts, motion test, move_and_slide |
| movement.py | PlayerMovement (input, gravity, jump, knockback, FOV) |
| building.py, aim.py, rays.py | placement rules and crosshair rays |
| combat.py | swing rays, sight past builds, knockback, slams |
| items.py | grenades: charge, throw, flight, clouds, impulse blast |
| sight.py | line of sight (builds, smoke) and the last-seen memory |
| match.py, match_actions.py | the tick: inputs, physics, score, timers |
| replay_io.py, scenarios.py, roundtrip.py | clips, running the game, comparing (compiled sim) |
| fast.py, graph.py | kernel fusion, CUDA graph step |
| consts.py, bench.py | cached constants, benchmark |
