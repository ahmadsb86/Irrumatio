# The learning bot

One network that learns the game by playing itself in the compiled sim (`sim/cpp`, the game's
exact rules). It sees what a player could know, chooses 15 times a second (move, jump, capture,
use, turn, look up or down) and presses the keys a player has.

    python -m bot.check                                    # the sim's bot side works and how fast it is
    powershell -File tools\train_bot.ps1 -Run night1 -Hours 8   # a night, started again if it stops
    python -u -m bot.train --run night1 --hours 8          # the same, once

- Everything is in `runs/bot/<run>/`: `last.pt` (the save it goes on from, every 5 minutes),
  `best.pt`, `final.pt`, `pool/` (old copies it plays against) and `log.jsonl`. The same `--run`
  goes on where it stopped, also after the power went out. `--hours` counts training time only.
- MSI Afterburner must run: without its temperatures nothing trains (`heat.py` slows down at
  83 C and stops at 88 C until it has cooled).

| File | What it does |
| --- | --- |
| `sim/cpp/bot/bot_obs.cpp` | what it sees, and which choices are possible |
| `sim/cpp/bot/bot_act.cpp` | choices to key presses and mouse turns |
| `sim/cpp/bot/bot_script.cpp` | 13 scripted opponents, one idea each (two are only for testing) |
| `sim/cpp/bot/bot_start.cpp` | made-up middles of matches, so it meets everything early |
| `sim/cpp/bot/bot_env.cpp` | the batch step, rewards, ends of matches |
| `net.py` | the player (with memory) and the judge, which sees both sides and only trains |
| `train.py` | self-play: itself, old copies, scripts, and rivals that only learn to beat it |

After a change of the rules a run can go on from an older bot instead:
`-More "--begin runs/bot/night1/final.pt"`. New numbers it sees go at the end of the list, so that this works.

A new run begins with a few minutes of copying the scripts (`school` in `train.py`), so that
self-play starts from someone who can cross the void, fight and carry a flag.

Rewards: winning the match, a little for captures, and hints (getting nearer to a flag, mints,
money and what it bought, damage) that fade to nothing before 60% of the run. Both sides' hints cancel out.

When a rule of the game changes, `sim/` changes with it, and the bot has to be trained again.

## How good is it?

`python -m bot.duel --run night1` plays whole matches between the finished bot and its older copies.
The scripts stop telling good bots apart after about two hours, this does not.

## Watching it and playing it

Double-click `bot.cmd`, or `python -m bot.show`. It plays with `brains/rules1.pt` (one hour from night1 under the rules of 2026-12-31); `brains/night1.pt` is the older one.

| File | What it does |
| --- | --- |
| `show.py` | the local server: bot against itself, or against a person, sent to the page 15 times a second |
| `page.html` | the arena as the minimap draws it (point at a tile to see its block), inputs, choices |
| `live.py` | one bot choosing live, with its memory; puts a real game's state into the sim's arrays, so it sees through the code it was trained with |
| `play.py` | starts the person's game and the bot's own, and talks to `bot_player/` over a local socket |
| `names.py` | what each of the 361 numbers is, in the order of `bot_obs.cpp` |
| `check_game.py` | two bots in the real game, unseen |

While you play, the red arrow is where the bot last saw you (faded when it can't see you), not where you are.
