# Perch
**In one sentence.** You stand on floating pieces, fly to whatever their arms point at, and must land on the enemy throne.

**Rules.** There is no floor. Space is 7 wide (x), 11 long (y), 4 high (z).
1. Blue's throne is (2,0,1), red's (4,10,2). Thrones never move and have six arms. Each player has 8 pieces: 4 rods (opposite arms), 4 elbows (right-angle arms).
2. An arm points at the first thing in its line, at any distance.
3. Each turn, do one: **fly** to what an arm points at; **slide** that piece, either colour, along the line; **turn** your own piece beneath you; or **drop**.
4. Slides and turns happen before flights. Thrones and occupied pieces cannot slide.
5. Landing on the opponent knocks him off; flights meeting head-on, or on one piece, are a 50/50 toss. Losers and droppers return home after 8 turns.
6. Landing on the enemy throne wins.

**Interference.** A piece in the way catches you. Each arm shows a line to its target.

**A normal turn.** You slide a stepping stone while he slides a catcher into your next flight.

**Why the straight line loses.** He slides his rod, arms sideways, into your lane. You land on it, cannot turn it, and are stranded.

**A combination.**
1. Blue, on (4,1,0), slides elbow F from (4,4,0) to (4,10,0), its arm pointing up at red's throne.
2. Red, on (6,7,0), slides a rod from (5,7,0) to (4,7,0), closing that lane.
3. Later Blue, on (0,1,0), slides elbow H from (0,5,0) to (0,10,0), pointing sideways at F.
4. Blue flies to H, then F, then the throne. Red must be home to pull F up out of the line.

**Hypothesis.** One slide changes every line through two cells. Wrong if most wins use fewer than three pieces.

**Biggest risk.** Sitting on your throne and tossing coins with every attacker.

**In Godot.** Flight along a line and sliding pieces. Arm lines are raycasts.

# Crosslight
**In one sentence.** Each player carries six lamps around, and wins by lighting four enemy lamps at once.

**Rules.** The arena is 12 wide (x), 9 long (y), with 4 see-through decks (z) joined by ramps.
1. Each lamp shines one endless beam in one of six directions. Decks and ramps let light through; the first lamp hit stops it.
2. A lamp hit by any beam, even its owner's, is bolted: nobody can move, turn or knock it. It still shines.
3. Beams meeting head-on stop each other and light nothing.
4. Each turn, walk one cell, or lift, place or knock a neighbouring lamp. You lift only your own, one at a time. Knocking sends an enemy lamp to its home row.
5. An enemy beam touching you sends you home for 4 turns, dropping your lamp. Bodies do not stop light.
6. Lamps start on home rows, blue on even columns, red on odd, pointing up. Four enemy lamps lit by you for two consecutive turns wins.

**Interference.** A lamp in a beam shields the one behind. Bolted lamps glow in the beam's colour.

**A normal turn.** You carry a lamp over or under enemy beams while he walks to knock your attacker.

**Why the straight line loses.** A lamp rushed forward is unlit, so he knocks it back in one turn. Guarding it with your own beam costs a second lamp.

**A combination.**
1. Blue's lamp at (3,1,0) shines along y, lighting red's at (3,8,0).
2. Red places R at (3,5,0) facing it; the beams cancel.
3. Later Blue lights R from (8,5,0).
4. Red blocks with a lamp at (6,5,0), which is now lit instead.
5. R is free but cannot leave: lifting it relights (3,8,0).

**Hypothesis.** Blocking costs freedom, so defences overload. Wrong if bolted lamps rarely decide games.

**Biggest risk.** Gridlock, or a home defender who knocks away everything.

**In Godot.** Carryable lamps with raycast beams, and a bolted state.
