Whole game designs, second batch. Written on paper only; none has been simulated yet.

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

# Ballast
**In one sentence.** Pads throw you to nearby lighter pads, so weight stacked on a pad makes it harder to enter but stronger to leave.

**Rules.** (column, row, level)
1. The void is 11 by 15, 4 levels. Fixed pads: centre C (6,8,1), holding the ball, and three per end, at columns 2, 6 and 10, level 3.
2. Each turn, step, ride, break a neighbouring piece, or plant or lift one of your four pads on your floors, levels 1 to 3. Also build one floor or ramp in a touching column. An eleventh piece removes your oldest.
3. Everything above a pad weighs 1: floor, ramp, pad, player, ball. Pad cells stay unbuilt.
4. Ride from any pad to any lighter one within 4 columns and rows. Your own weight counts where you leave.
5. Landing on the opponent sends him home and takes the ball. Ties bounce back.
6. Carriers can only ride. Bring the ball to an enemy end pad to score. First to 3.

**Interference.** Only weight. Loaded pads sink, and arcs point to lighter pads.

**A normal turn.** You load your launch pad while he loads your landing.

**Why the straight line loses.** You plant a pad at row 12. He puts two floors over it. Weighing 2 with the ball, you cannot enter; weighing 3, he can hit you.

**A combination.**
1. Blue plants P (6,12,1).
2. Red builds two floors over P.
3. Blue builds one over C. A carrier there weighs 3, beating P.
4. Red adds P's last possible floor.
5. Blue adds a second over C and takes the ball, weighing 4.
6. Unless Red stands on P or breaks C's floors, Blue rides to P and weighs 5 on Red's floors. A guarded end pad weighs at most 2, so Blue scores.

**Hypothesis.** Every block is also a launcher. Wrong if players rarely launch from enemy weight.

**Biggest risk.** Endless stacking and breaking around C.

**In Godot.** Sinking pads, arcs and a throw.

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

# Overhang

**In one sentence.** Carry a ball to the enemy's home mast along your lit cables, while each cable cuts enemy cables passing beneath it.

**Rules.**
1. Thirteen fixed masts, seven cables each. Beside a mast, spend a turn hanging a cable to a mast within 8 cells, or taking yours back.
2. A cable is lit while lit cables join it to your home mast. Once dark, it stays dark until you touch one of its masts while that mast is lit.
3. A lit cable drops a curtain of light. Enemy cables passing through it go dark. Players walk through.
4. Touching an enemy cable with your body also darkens it.
5. Riding your lit cable takes one turn. The ball starts at the centre mast and moves only with a rider. Three goals win. Cables stay after goals.
6. Neighbours may duel. A losing carrier leaves the ball at the last mast.

**Interference.** Two cables in 3D almost never touch, but a cable does cross a curtain. The lower one visibly enters it and goes dark beyond.

**A normal turn.** You extend, double a weak stretch, or hang over theirs, while the opponent gets above the cable feeding you.

**Why the straight line loses.** Blue's fastest goal takes eight turns. Red cuts his first cable on turn five, as below.

**A combination.** Masts are (x, z, height).
1. Red hangs home (20,6,1) to (14,7,3) and rides.
2. Red hangs on to (8,2,4), seemingly a detour, and rides.
3. Blue has hung home (0,6,1) to (6,5,3) to the centre (10,6,2), and has the ball.
4. Red hangs (8,2,4) to (3,7,2), over Blue's first cable. Everything Blue has goes dark.
5. A second route through (3,7,2), hung earlier, would have saved him.

**Hypothesis.** Seven cables cannot reach, cut and double everything. Wrong if cuts rarely decide goals, or deeper search stops winning.

**Biggest risk.** Some routes can never be passed over; here the shortest takes six cables. Only rule 4 stops those, or a defender walling his home with such cables.

**In Godot.** Cables with transparent curtains and a crossing test. Cable riding and a carried ball.

*Other masts: (17,5,2) (12,10,4) (2,1,2) (18,11,2) (5,1,3) (15,11,3).*

# Cribwork

**In one sentence.** Stack bars like a log cabin to ring high bells, where bars may rest on enemy bars and falling bars smash what they rested on.

**Rules.**
1. You walk only on bars and your home shelf (x = 0 or 16). Rocks stand at x = 4, 8, 12 and z = 0, 4, 8, 12.
2. Each player has eight level bars, five cells long. Each turn, walk one cell (climbing at most one level), place a bar, or pull your own, within four cells.
3. A bar's two ends rest on two different things: rocks at level 1, bars of any colour above. Bars never share a cell.
4. A bar losing either end falls and breaks every bar directly beneath it, one level down. All return to their owners. Anyone aboard is out 8 turns.
5. Five bells hang above level 4 at x = 8, z = 2, 4, 6, 8, 10. Ring one, permanently, from your own bar beneath it. Three win.

**Interference.** Cutting means removing support, so only a support already standing saves you. Colour shows who carries whom.

**A normal turn.** You add a level or pull a support, while the opponent rests one end on your bar and one on his own, ready to pull his.

**Why the straight line loses.** A private tower takes seven bars. The enemy lays one bar beside it and hooks another across. He pulls the first; the hook falls and breaks your base.

**A combination.**
1. Blue lays P, level 1, (8,4) to (8,8), and later stands on (4,4) to (4,8).
2. Red lays Q, (12,4) to (12,8).
3. Red rests two level 2 bars across P and Q, at z = 4 and 8.
4. Red lays two level 3 bars across those, at x = 8 and 12. One more rings z = 6.
5. Blue pulls P. The level 2 bars fall, Q breaks, level 3 follows: five Red bars for one pull.

**Hypothesis.** Sharing supports is fast but hands over a trigger, so old low bars decide late fights. Wrong if shared supports rarely matter.

**Biggest risk.** Wrecking is cheaper than building, so nobody ever rings a bell.

**In Godot.** Snapping bars with a support check each turn. Falling, breaking and bells.
