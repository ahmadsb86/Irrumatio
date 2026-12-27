# Overhang

**In one sentence.** Carry a ball to the enemy's home mast along your lit cables, while each cable cuts enemy cables passing beneath it.

**Rules.**
1. Thirteen fixed masts, seven cables each. Beside a mast, spend a turn hanging a cable to a mast within 8 cells, or taking yours back.
2. A cable is lit while lit cables join it to your home mast. Once dark, it stays dark until you touch one of its masts while that mast is lit.
3. A lit cable drops a curtain of light. Enemy cables passing through it go dark.
4. Touching an enemy cable with your body also darkens it.
5. Riding your lit cable takes one turn. The ball starts at the centre and moves only with a rider. Three goals win. Cables stay up.
6. Neighbours may duel. A losing carrier leaves the ball at the last mast.

**Interference.** Cables in 3D almost never touch, but they do cross curtains. The lower one visibly goes dark there.

**A normal turn.** You extend, double a weak stretch or cut, while the opponent gets above the cable feeding you.

**Why the straight line loses.** Blue's fastest goal takes eight turns. Red cuts his first cable on turn five, as below.

**A combination.** Masts are (x, z, height).
1. Red hangs home (20,6,1) to (14,7,3) and rides.
2. Red hangs on to (8,2,4) and rides.
3. Blue has hung home (0,6,1) to (6,5,3) to the centre (10,6,2), and has the ball.
4. Red hangs (8,2,4) to (3,7,2), over Blue's first cable. Everything Blue has goes dark.
5. A second route through (3,7,2), hung earlier, would have saved him.

**Hypothesis.** Seven cables cannot reach, cut and double everything. Wrong if cuts rarely decide goals.

**Biggest risk.** Some routes can never be passed over; here the shortest takes six cables. Only rule 4 stops those, or a home walled with them.

**In Godot.** Cables with curtains and a crossing test. Cable riding and a ball.

*Other masts: (17,5,2) (12,10,4) (2,1,2) (18,11,2) (5,1,3) (15,11,3).*

# Cribwork

**In one sentence.** Stack bars to ring high bells, resting on enemy bars, while falling bars smash what held them.

**Rules.**
1. You walk only on bars and your home shelf (x = 0 or 16). Rocks stand at x = 4, 8, 12 and z = 0, 4, 8, 12.
2. Each player has eight level bars, five cells long. Each turn, walk one cell (climbing one level at most), or place or pull your own bar within four cells.
3. A bar's two ends rest on two different things: rocks at level 1, bars of any colour above. Bars never share a cell.
4. A bar losing either end falls and breaks every bar directly beneath it, one level down. All return to their owners. Riders are out 8 turns.
5. Bells hang above level 4 at x = 8, z = 2, 4, 6, 8, 10. Ring one for good from your own bar beneath. Three win.

**Interference.** Cutting means removing support, so rerouting afterwards is too late. Colour shows who carries whom.

**A normal turn.** You add a level while the opponent bridges your bar and his, ready to pull his.

**Why the straight line loses.** A private tower takes seven bars. The enemy lays one beside it, rests another across both, then pulls the first. Your base breaks.

**A combination.**
1. Blue lays P, level 1, (8,4) to (8,8), and later stands on (4,4) to (4,8).
2. Red lays Q, (12,4) to (12,8).
3. Red rests two level 2 bars across P and Q, at z = 4 and 8.
4. Red lays two level 3 bars across those, at x = 8 and 12. One more rings z = 6.
5. Blue pulls P. Level 2 falls, Q breaks, level 3 follows: five Red bars.

**Hypothesis.** Sharing is fast but hands over a trigger. Wrong if shared supports rarely decide bells.

**Biggest risk.** Wrecking is cheaper than building, so nobody rings anything.

**In Godot.** Snapping bars with support checks. Falling and bells.
