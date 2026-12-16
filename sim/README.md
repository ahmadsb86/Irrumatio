# sim: headless match simulator

## The compiled sim (sim/cpp, sim/native.py)

The sim training uses: C++ on the CPU, one match per thread (OpenMP), the
whole tick in one compiled call. It runs the game's own rules: the grid
movement of `player/grid_body.gd` and `player_movement.gd` line for line,
with the same float32 / float64 roundings, and the body's yaw as the game
holds it (Node3D.rotate_y accumulating a float32 basis, the stored scale on
`rotation.y = yaw`). Movement and respawns come out bit-exact against the game.

```
python -m sim.native                                   # build (MSYS2 UCRT g++; also automatic)
python -m sim.roundtrip --clips 48 --seconds 6 --both  # compiled sim vs the real game
python -m sim.bench --native --envs 1024 4096          # throughput
```

State lives in numpy arrays shared with the C++ (`IRR_FIELDS` in
`sim/cpp/irr.h`); `NativeMatch` shows them with `Match`'s field names as CPU
torch tensors, so code written for `Match` reads it unchanged. Writing `yaw`
from Python resets the body's basis like `rotation.y = yaw`; writing world
slots directly needs `m.world.reindex()`. `roundtrip --torch` runs the old
PyTorch sim below (move_and_slide physics, no longer what the game does).

| File | What |
|---|---|
| irr.h | constants, the state layout, every part's functions |
| world.cpp | piece slots, cell index, registry order, build points |
| grid_body.cpp, movement.cpp | GridBody and PlayerMovement, the yaw basis |
| geom.cpp | camera, piece and player ray casts |
| building*.cpp, combat*.cpp, bat*.cpp | placement, swings, bat throws |
| items.cpp, sight.cpp | grenades and clouds, line of sight and memory |
| match.cpp, api.cpp | the tick, the C interface |
| rl/ | the macro bot's planner, walk graph, pilot and observation |

## The PyTorch sim (old)

A batched PyTorch copy of an Irrumatio match: thousands of matches step at
once on the GPU (or CPU). It's checked against the real game by round trips:
the same inputs are replayed in Godot and every tick is compared.

## What it covers

The sim covers walking, jumping, gravity and falling, crosshair building (real
placement rules, reach, quota), breaking, bat swings (hit rays, reach, facing,
knockback scaled by health), light and heavy swings (cooldowns, the 0.5 s
stun, damaged builds: a light hit marks a piece, a second or a heavy one
breaks it), smoke and impulse grenades (charge, flight, landing cell, 1.5 m
clouds, the impulse push), slams, damage, respawn delays and scoring.
`sight.py` is what each player can see of the other (past builds and smoke)
and a memory of where it was last seen, for the bot.
Slams use one rule in both: a hit whose knockback path (horizontal push speed
x 0.35 s + radius) is blocked by a piece adds 20 damage (`combat.slams`,
`player/slam_rule.gd`). Build points: 45 per player out of 90; a build costs 1 on the line's layer and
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
python -m sim.roundtrip --clips 48 --seconds 5 --both   # sim vs real game
python -m sim.bench --envs 4096 16384                   # throughput
```

`roundtrip` makes random input clips, runs them in the sim, replays them in
the game (`Summer.exe --headless --fixed-fps 165 ... -- --replay=CLIP
--replay-out=OUT`, see `replay/`), and prints the first differing tick of each
clip. Discrete state must match exactly; positions within 2 cm.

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
(650 matches at real-time speed); unfused about 35k. Add `--device cuda
--compile` to `roundtrip` and `--compile` to `bench`. `graph.GraphStep`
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
| replay_io.py, roundtrip.py | clips, running the game, comparing |
| fast.py, graph.py | kernel fusion, CUDA graph step |
| consts.py, bench.py | cached constants, benchmark |
