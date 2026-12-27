# Roots

**In one sentence.** Every ramp takes the colour of whatever it points at, you can only stand on your colour, and turning one ramp can recolour a whole road.

**Rules.** The void is 9 wide, 13 long, 4 high (column, row, level). Home walls stand at rows 0 (Blue) and 14 (Red).
1. A ramp points out of its low end, a floor straight down, at the first piece or home in line, at any distance.
2. Follow the pointers: a piece takes the colour of the home its trail reaches. Otherwise it is grey.
3. Each turn, step to a neighbouring piece of your colour, at most one level up. Then place a piece or turn any ramp, within one cell.
4. You own ten pieces. An eleventh removes your oldest.
5. Ending two turns running off your colour drops you: out for 8 turns.
6. Stepping onto the enemy home scores. First to 3.

**Interference.** A piece put into a gap catches the pointer crossing it. Colour visibly runs along the beams.

**A normal turn.** You extend your road while he looks for the ramp it hangs from.

**Why the straight line loses.** He turns one ramp behind you, and everything ahead goes with it.

**A combination.** All on level 1.
1. Blue, at (4,7), places S at (3,7), pointing home down empty column 3.
2. Blue reaches (4,8), with ramps on rows 1 to 9. Red comes down column 5 to (5,5).
3. Red turns (4,5) towards himself. Blue's rows 6 to 9 turn red. Red walks on.
4. Blue turns (4,7) west, onto S: safe.
5. Blue turns (5,7) west, onto (4,7). Red's road beyond it turns blue.
6. Red cannot mend that in one move, and falls.

**Hypothesis.** Each ramp is road, support and possible traitor. Wrong if deeper search stops winning, or spare supports rarely matter.

**Biggest risk.** Whoever strikes first when the players meet may always win.

**In Godot.** Low wedges that turn. Pointers are raycasts.

# Outnumbered

**In one sentence.** Every ramp aims at one thing, supporting a friend or attacking an enemy, and anything with more attackers than supporters breaks.

**Rules.** Solid ground, 11 by 11, 4 levels of building (column, row, level).
1. Red's crowns are (3,10,1), (6,10,1) and (9,10,2). Blue's are (9,2,1), (6,2,1) and (3,2,2). Break two to win.
2. A ramp aims flat out of its high end at the first piece or crown in line, at any distance.
3. Anything outnumbered at the end of a turn cracks. If still outnumbered a turn later, it breaks.
4. Each turn, step, then place a piece or take back your own, within one cell and one level.
5. You own ten pieces. No breaking by hand, no duels.

**Interference.** Any piece in a line takes the aim meant for the one behind. Beams show aims. High beams clear low pieces.

**A normal turn.** You add an attacker while he adds support, blocks its line or attacks it from the side.

**Why the straight line loses.** One ramp aimed at a crown only cracks it. Red drops a floor in the line, then attacks your unsupported ramp from the side.

**A combination.**
1. Blue aims A, at (3,5,1), north at a crown. Red blocks with floor F at (3,8,1).
2. Red supports F with ramp G at (6,8,1), aiming west. A now looks useless.
3. Blue aims C, at (6,4,1), north at G. Red supports G with H at (6,9,1), aiming south.
4. Blue aims B, at (8,8,1), west at G, outnumbering it.
5. If G breaks, A outnumbers F and C outnumbers H together. Each shields a crown, and Red mends one per turn.

**Hypothesis.** A ramp has one aim but several jobs, so defences overload. Wrong if deeper search stops winning, or single attackers cause most breaks.

**Biggest risk.** Every threat may have a cheap block, so careful players never finish.

**In Godot.** Crowns, and pieces that crack and break. Aims are raycasts, counted each turn.
