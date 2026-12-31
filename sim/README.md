# sim: headless match simulator (sim/cpp, sim/native.py)

C++ on the CPU, one match per thread (OpenMP), the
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
python -m sim.bench --envs 1024 4096         # throughput
```

`NativeMatch(envs)` is a real match. `respawn_delay` and `buy_time` are the
game's two waits (0 now). `slots` is how many pieces fit: builds are limited by
bricks only, so give 512 or more (`near_overflow` counts pieces that didn't fit).
`line=True` is the old line with the full loadout and free builds, as in the game's dev
runs (`SeedLayout.with_line`); the round trip's `line` clips and the benchmark use it.

State lives in numpy arrays shared with the C++ (`IRR_FIELDS` in
`sim/cpp/irr.h`); `NativeMatch` shows them under the same names as CPU torch
tensors. Writing `yaw`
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

Everything else should be equal, nearly always to the last digit: in 240 clips (75
minutes) the largest gap in a position was 0.0004 mm.

| File | What |
|---|---|
| irr.h | constants, the state layout, every part's functions |
| world.cpp | piece slots, cell index, registry order |
| grid_body.cpp, movement.cpp, jump_assist.cpp, walls.cpp | GridBody, PlayerMovement and its parts, the walls, the yaw basis |
| geom.cpp | camera, piece and player ray casts |
| building*.cpp, combat*.cpp, bat.cpp | placement, swings, bat throws |
| hand.cpp | items in hand, the shop, build prices, what a life starts with |
| flags.cpp | flags, captures, mints, a match's start and end |
| teleport.cpp | placing, picking up, capturing, links, going through with the bat |
| items.cpp, sight.cpp | grenades and clouds, line of sight and memory |
| match.cpp, api.cpp | the tick, the C interface |

On the Python side, `native.py` wraps the DLL, `scenarios.py` and `roundtrip.py` make and
compare the clips, `replay_io.py` runs the game, `config.py` holds the few constants they
share and `bench.py` measures speed.
