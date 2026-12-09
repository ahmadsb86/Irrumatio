# sim: headless match simulator

A batched PyTorch copy of an Irrumatio match: thousands of matches step at
once on the GPU (or CPU). It's checked against the real game by round trips:
the same inputs are replayed in Godot and every tick is compared.

## What it covers

The sim covers walking, jumping, gravity and falling, crosshair building (real
placement rules, reach, quota), breaking, bat swings (hit rays, reach, facing,
knockback scaled by health), slams, damage, respawn delays and scoring.
Physics runs at 165 Hz and is a port of Godot's `move_and_slide` and motion test
(`body.py`, `collide.py`).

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

- **Slams** follow the simple rule: a hit whose knockback path (horizontal push
  speed x 0.35 s + radius) is blocked by a piece adds 20 damage. The game still
  has its own slam rule, so these show as "(slam rules differ)".
- **Edge contact noise**: Godot finds contacts with GJK, whose tolerance moves a
  body by a fraction of a millimetre. Right at a piece edge that can flip
  `on_floor` one tick early or late. These show as "(edge contact noise)".
- **Placement ties**: when two candidate cells are almost equally close to the
  crosshair, the sim picks by distance then along-ray order. The game scans
  them in sequence.
- **Nearby pieces only**: building looks at the 32 pieces nearest the camera
  (all that can matter within 6 m). `Match.near_overflow` counts builds where
  more were in range.

## Speed

`Match(envs, device="cuda")`. A step is many small tensor ops, so throughput
grows with the batch size (about 80k env-steps/s at 16k envs on an RTX 3060).
`graph.GraphStep` replays a step as one CUDA graph with identical results. It
only pays off once the ops are fused (`torch.compile` needs Triton).

## Files

| File | What |
|---|---|
| config.py | every constant, with the game file it comes from |
| world.py | pieces per env (slots, registry order, quota) |
| collide.py, body.py | contacts, motion test, move_and_slide |
| movement.py | PlayerMovement (input, gravity, jump, knockback, FOV) |
| building.py, aim.py, rays.py | placement rules and crosshair rays |
| combat.py | swing rays, knockback, slams |
| match.py, match_actions.py | the tick: inputs, physics, score, timers |
| replay_io.py, roundtrip.py | clips, running the game, comparing |
| graph.py, consts.py, bench.py | CUDA graph step, constants, benchmark |
