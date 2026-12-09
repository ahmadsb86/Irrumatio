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
