# Brief for rule designers

Haiqa is designing a 3D game (two players race to opposite ends, fight in melee, and build
floors and ramps). This folder is its 2D turn-based abstraction. We want rules where:

1. **Building is the game.** Structures (routes, high ground, walls, traps, cutting the other
   side's structure) decide points. This is the one thing that must stay.
2. **Luck matters a little, not a lot.** Not a chain of coin flips like the last game, where 73% of points
   involved a duel and the last duel's winner got 90% of them.
3. **Simple rules, deep play.** A person learns it in two minutes. Prefer one strong mechanism to four weak ones.

You own ONE idea (your lane) and one folder, `variants/NAME/`. Try it, measure, change it, measure
again. Don't sit on a rule set that isn't working: change it or drop it. Be creative inside the lane.

## The base game (core/engine.js, read it first, it is short)

7 x 9 grid of void. Each end has a 3-wide unbreakable platform. 3 actions a turn: step; build a floor
or ramp on an empty neighbouring cell, joined to the tile you stand on; break a neighbouring
piece (2 actions). One piece per cell. Walk level, up ramps, or drop down. Breaking the tile under the
opponent sends them home. Stepping onto the opponent is a duel (50%, +25% per level you are above),
loser goes home. Reach their platform to score, first to 3, builds stay. A piece costs 1 + height build points,
and whoever breaks it gets them. 40 turns without a point: whoever is further along gets it.

Base card (100 games a line, 800 futures an action):
deeper 64%, luck 68%, skillVsLuck 57%, noRamp 68%, noBreak 92%, noDuel 51%, unfinished 2%, blue wins 52%,
points: walk 73% / clock 27%, 25.8 turns a point, 0.74 duels a point, 46% of points had a duel.

## How to work

- `mkdir variants/NAME`, copy `core/engine.js` there, edit your copy. Touch nothing else in the repo: no
  edits to `core/`, `tools/`, other variants, the Godot game, and no git commits.
- Keep the exported functions and their meaning (the bot, page and tools rely on them). Any new state must go in
  `newGame`, `clone`, `copy` AND `key`. `chance()` is the only source of randomness: a duel chance, or -1.
  0 and 1 are fine and mean a certain result. At least END must always be legal while nobody has won, and turns must always pass eventually.
  New action types: use type 5 is END (20..23), so start at 24 (type 6) and add a name at that index in ACTION_NAMES.
- **Teach the bot your rules through `distance()`/`guess()`.** They are its only knowledge. If scoring needs a flag,
  distance must mean "actions until I score with the flag". A bot that doesn't understand a rule makes a good rule look bad. Keep them
  fast: they run about 100,000 times a second. Check with `deeper`: if 4x thinking doesn't win, suspect the bot first.
- Make rules switchable in DEFAULT_RULES where cheap, so you can compare without editing (card.js takes overrides).
- Export `INFO = { name, tagline, rules: [short sentences a new player reads, complete and exact] }`. If something new
  must be seen on the board, export `marks(s)` returning `[{ cell, kind: 'flag'|'crown'|'shield'|'crack'|'dot', team: 0|1|-1, label }]`.
- Log events with `if (s.log) s.log.push({ type: 'something' })`: every type is counted per game on the card.

## Running games: ONLY through the farm

This PC overheated before (100 C). Every simulated game goes through one temperature-guarded farm shared by all
designers. **Never run self-play directly with node, never start another guard or farm, never raise its limits.**
`tools/check.js` (seconds, one core) is the only thing you run directly.

    node tools/check.js variants/NAME/engine.js                         # after every edit
    node tools/card.js variants/NAME/engine.js 40 400 '{}' only=mirror,luck,deeper    # quick look
    node tools/card.js variants/NAME/engine.js 100 800                  # full card, for a set you believe in

Eight designers share the farm, so a quick look takes several minutes and a full card can take up to an hour. Run cards with
run_in_background and end your turn's waiting by letting the notification wake you, or do design work meanwhile. Send one
card at a time. Aim for about 5 to 8 quick looks and 1 or 2 full cards in total. `runs/NAME-games.json` holds the mirror games' action lists; read or replay a few (single
game, replaying moves is fine to do directly) to see what bots actually do. Numbers from 40 games are +-15%, so don't chase small differences.

## What good looks like

| line | target | meaning |
|---|---|---|
| luck | 53 to 62% | bots of equal skill, one wins an even duel 75% of the time, the other 25% |
| skillVsLuck | 62% or more | thinking beats luck |
| deeper | 68% or more | there is something to find by thinking |
| noRamp | 65% or more | height matters |
| noBreak | 60 to 85% | tearing down matters, but isn't the whole game |
| points with a duel | under 40% | |
| unfinished | 0 to 2%, clock points under 15% | no standoffs |
| blue (first) wins | 45 to 55% | |
| turns a point | 8 to 25 | |

Low luck because nobody ever fights is NOT the goal: a threat of a duel that shapes building is ideal. 0% duels is acceptable only if
something else (falls, cutting routes) gives tension.

## Report back (your final message, under 500 words)

1. Final rules in plain sentences. 2. The final full card, pasted. 3. The sequence of rule sets you tried, one line each: rule, key
numbers, verdict. 4. What strategies you saw bots use in replays (cite a game index and turn), honestly, including "none".
5. The one mechanism from your lane most worth combining with others. 6. Anything you doubt. Don't oversell: a negative result is useful.
