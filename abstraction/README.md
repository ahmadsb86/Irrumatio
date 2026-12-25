# GRID

A 2D, turn-based abstraction of the 3D game: two players race to opposite ends of
a board, moving pieces that open portals. Open `index.html` in a browser. Each
side is a human or a bot (New game). There is no build step.

The plan: tune these rules with a search AI until simple rules give deep play,
then carry what works back into the 3D game.

## Files

- `engine.js`: every rule, no drawing. Works in the browser and in Node.
- `game.js`, `style.css`, `index.html`: the screen, input and animation.
- `tests/engine.test.js`: `node --test "tests/*.test.js"`
- `tools/selfplay.js`: rough balance check, `node tools/selfplay.js 40 '{"walk":"free"}'`
- `ai/board.js`, `ai/search.js`: the bot, a Monte Carlo tree search. No neural net, no training.
- `opponent.js`: bots on the page.
- `tools/gentle.ps1`: **start every bot test through this.** It holds the processor near 78 C.
- `tools/depth.js`: does thinking longer keep winning? `tools/tune.js`: compare bot settings.
- `tools/rules.js`: same bots under different rules, side by side.
- `tools/exact.js`: solves tiny boards completely and checks the bot's moves against the truth.
- `original/`: the earlier sandbox prototype and its notes, untouched.

## Rules (defaults are in `DEFAULT_RULES`)

- 12 x 12. Blue starts at the bottom and scores on the top row; red the reverse. First to 5.
- 3 moves a turn. A step (4 directions) costs 1 on a tile your team holds, 2 elsewhere.
- Line pieces hold their row and column, diagonals both diagonals, zones the 8 tiles around.
- Two of your pieces link when one stands on a tile the other holds. Teleporting along a link costs 1.
- Any piece standing on a link's line blocks it. When opposing links cross, the newest wins.
  A link is as new as its most recently placed piece.
- Pick up a piece by standing on it (free), carry one at a time, place it (1 move) on an
  empty tile your team holds, but never on the row you score in.
- Moving onto the opponent starts a 50/50 duel. The loser goes home. The turn ends.
- After a point both players go home, pieces stay, and whoever was scored on moves first.
- Anyone sent home keeps what they carry.
- The third time the same position comes up, both go home and nobody scores.

## Decisions worth knowing

- **Walking costs 2 off your ground** because with free walking the starter simply walked
  across: in 40 self-play games the first player won all 40 and nobody touched a piece.
  With this rule and central starts it was 24 to 16, with about 12 duels and 14 teleports a game.
  The self-play bot is shallow, so read those as "not obviously broken", not as "balanced".
- **Sliding** a piece along its own link does not make that link new, and putting a piece back
  where it was changes nothing. Otherwise wiggling a piece would win every crossing.
  In the prototype a slid link could still cut an unrelated link; here it counts as old for all.
- **A cut link comes back** when its cutter is cut or removed. The prototype let a dead link keep
  cutting, which left gaps on screen with no visible cause.
- Links and ground are always derived from the pieces, never remembered, so undo and AI search
  need only the state object.
- The other cut modes and rule variants are under New game, "Rule experiments".
