# rl: self-play PPO on the GPU sim

Trains one policy for both players on `sim/` (see the RL plan doc). Nothing in
the game changes; an in-game pilot (`ai/`) comes later.

```
python -m rl.test_env                      # mirroring + zero-sum reward checks
python -m rl.train --run NAME --minutes 30 # train (add --resume to continue)
python -m rl.eval --run NAME               # test set: the policy vs each scripted bot
python -m rl.report --run NAME             # runs/NAME/report.html
```

| File | What |
|---|---|
| spaces.py | the 5-part action (move, jump, action, turn, look), 6 ticks per decision, the mirror |
| obs.py | what a player sees (itself, opponent, clock, bridge, last action, 9x5x5 piece grid) |
| env.py | training rounds: rewards, shaping, curriculum starts (gaps, random positions, random pieces) |
| bots.py | idle, runner, chaser, breaker |
| pool.py | opponents per round: self 50%, snapshots 35% (the ones it loses to more), bots 15% |
| net.py, ppo.py | the network and the PPO update |
| train.py, eval.py, report.py | the loop and checkpoints, the test set, the report page |

A training round ends at the first point (a win) or after 20 s (a draw), so
each round can draw a new opponent and start. Rewards: point +-10, hit +-0.5
per 20 damage, kill or ring-out (a fall within 4 s of being hit) +-3, suicide
-3 fading to -1; shaping (progress along the bridge, +0.2 for first standing
on a piece you built) fades out once the policy beats idle > 90% and runner
> 60% (train.py `GATE`).

The sim runs about 64k ticks/s at 8,192 matches on an RTX 3060, so each match
gets about 8 ticks a second: a 20 s round takes about 7 minutes of wall time.

## Compiled env (--native)

`rl/nmenv.py` NativeMacroEnv runs whole macro decisions in C++ (`sim/cpp/rl/`: planner,
walk graph, pilot, observation, scripted bots) on the compiled sim, one match per CPU
thread: about 2.4M match-ticks/s on 24 threads against 4.4k for MacroEnv on the GPU. Add
`--native` to `rl.mtrain` / `rl.strain`. `python -m rl.test_native_macro` checks it against
the Python planner (`--bench` for speed).

## Macro bot (league training)

The macro bot picks a plan about every 0.11 s (18 ticks) instead of keys, and
code carries it out: walk to a spot (pathfinding over the pieces, never off an
edge by accident), head for their spawn, go to the opponent, attack (straight
or from their side), break (under them, the bridge ahead, their nearest
build), build a floor or ramp beside it, nudge (one raw step, maybe a jump),
wait, or walk off the edge; a heavy swing, drop a smoke, or throw a smoke or
an impulse grenade at the opponent. Options it can't use now are masked out.
It knows every build, but sees its opponent only in line of sight
(sim/sight.py): otherwise where it last saw it and how long ago. It also sees
the whole arena (an arena box input), damaged pieces and smoke.

The skill bot (`rl.strain`) imitates the scripted tactician, then plays PPO
against itself, snapshots and scripted bots. In the last `--record-minutes`
(default 5) it records some rounds for the top-down viewer:

```
python -m rl.strain --run NAME --minutes 60       # writes runs/NAME/replays/*.json at the end
python -m rl.viz --run NAME                       # opens the replays in the browser (pieces of rounds)
python -m rl.viz --showcase 3                     # after mexport: 3 whole games, first to 7, in the real game
python -m rl.mexport --run NAME --file best.pt --parity 24
tools\play_vs_ai.ps1 -Vision                     # play it; a second tab shows what the bot sees
```

```
python -m rl.test_macro                            # options do what they say
python -m rl.mtrain --run NAME --minutes 360 --steps 4
python -m rl.versus --run NAME --old night1        # vs scripted bots and an old-style run
python -m rl.mexport --run NAME [--parity 24]      # -> ai/macro_policy.json
```

| File | What |
|---|---|
| options.py, macro.py, macro_goals.py | the option list, the mask, and the plan each option becomes |
| nav.py | the walk graph and breadth-first search, batched on the GPU |
| pilot.py | carries a plan out tick by tick (keys, turning at 900 deg/s, presses) |
| menv.py, mobs.py, mnet.py | rounds with macro options, what the bot sees, the masked network |
| league.py, mtrain.py | main bot + main exploiter + league exploiter, curriculum, PPO |
| versus.py, mexport.py | test set (incl. vs night1), export + GDScript parity cases |
| strain.py, tactics.py | the skill bot trainer, the scripted tactician it imitates |
| viz/ | top-down viewer: viewer.html, record.py (late-training rounds), hook.py, `python -m rl.viz` |

Play it: `tools\play_vs_ai.ps1 -Policy res://ai/macro_policy.json`. The game's
copy (ai/ai_nav.gd, ai_plan*.gd, ai_steer.gd, ai_macro_*.gd) is checked
against Python by `tools/ai_macro_parity.gd`.
