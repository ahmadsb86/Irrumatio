# Brief 2: big boards, real structures

Read BRIEF.md first (how to edit an engine, use the farm, report). It all still applies, except where this file differs.

Haiqa's words: "big grid sizes, a lot of spatial complexity in the bots. they should be building wings and like
crazy structures that really help them make an advantage. not just something super linear where the
strategy comes down to how you play the straight line between the two ends."

Start from `variants/wings/engine.js`, not core: copy it to `variants/NAME/engine.js`. It has an 11x13 board, `beam` (one action
lays up to 3 floors in a line), `run` (one action along your own straight pieces), and lamps on the wings: a lamp counts while a chain of
your own pieces joins it to your platform, and the lead in lamps moves a shared light toward a point. Bots there already build
trees with arms to both sides, cut each other's branches, and go around. High ground fights: a level above always wins, else 30%.

What was learned the hard way:
- The first version ended every turn doing nothing, because the bot's `guess()` gave no slope toward lamps. **Watch a game after
  every rule or guess change** before spending farm time: `node tools/one.js NAME 600 '{}' SEED` (one game, one core, about 15 s,
  allowed directly, one at a time) then `ONE=1 node tools/show.js NAME 0 1 30` prints the boards.
- A target in the middle column makes everything one line again. A bridge half way across helps both sides equally.

Extra lines on the card: `narrow` (full bot against one that may only build in the three middle columns) and "biggest structure"
(pieces, columns, % outside the middle, loops, arms; winner / loser).

Targets on top of BRIEF.md's: narrow at least 80%; 6 or more columns used; at least 40% of pieces outside the middle; more than one viable plan
(points won in more than one way, none above 80%); luck 50 to 60%; deeper at least 68%; unfinished 0 to 5%; 12 to 40 turns a point;
whoever starts a point gets it 40 to 60%.

Farm use: five designers share it and it is slower than before (it runs cooler). Quick look:
    node tools/card.js variants/NAME/engine.js 24 500 '{}' only=mirror,luck,deeper,narrow
At most 5 quick looks and one 60-game card. Run them in the background, one at a time. Never start or stop the guard or farm, never raise its limits.
If the machine is short of time, a well-watched good game beats another card. Edit only your own folder. No git commits.
Finish within about 75 minutes. Final report under 400 words: rules, last card, what was tried, the structures you SAW (game, turn, a printed
board or two), doubts. A negative result is useful.
