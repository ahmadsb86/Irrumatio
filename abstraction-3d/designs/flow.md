# Last Touch

**One endlessly rolling ball takes the colour of the last ramp it touched and paints every ring it passes through.**

**Rules.**
1. The board is 9 by 9, with rails. Five two-way rings hang at (5,5,2), (3,8,2), (7,2,2), (2,4,1) and (8,6,1), written (x, y, level). You win when four show your colour at once.
2. The ball starts at the centre and moves two steps per turn. It rolls straight, bounces off rails, and drops without a floor.
3. A ramp entered at its low end lifts the ball one level. Hit from behind, it bounces the ball back and shatters. Entered any other way, it sends the ball out of its low end.
4. Every ramp touch colours the ball. Floors never do.
5. You own eight pieces, and a ninth removes your oldest. No ramp may touch a ring, and nothing goes in the ball's current or next cell.
6. Breaking a piece costs a turn. Duels stay.

**Interference.** A ramp added upstream moves the ball off everything downstream. A glowing line shows its next twelve steps.

**A normal turn.** You set a ramp two bends ahead while they recolour or break an earlier one.

**Why the straight line loses.** A straight shuttle lights only one ring. Red's next ramp takes ball and colour.

**A combination.**
1. Early, Blue puts P at (2,2,1), low end north.
2. Blue adds R at (5,2,1), low end west, and a floor at (6,2,2).
3. Much later, the ball rolls east on row 8. Blue puts Q at (5,8,1), low end south.
4. The ball now runs Q, R, P, then ring (2,4,1).
5. If Red bounces it back at (3,2,1), it climbs R and lights (7,2,2) blue instead.

**Hypothesis.** Blocking also claims, so attack and defence are one move. It is wrong if random ramps score near 50% against search.

**Biggest risk.** Rings keep flipping and nobody reaches four.

**In Godot.** A grid-stepped ball with a predicted line. Five colour-changing rings.

# Heavy Ball

**One ball rolls through a shared structure, and you score when it leaves over the opponent's edge.**

**Rules.**
1. The board is 9 wide, 13 long, with side rails. The ball crossing your end, at any column or height, is their point. First to three.
2. The ball starts at the centre and moves two steps per turn, twice your speed. It rolls straight and drops without a floor.
3. A ramp entered at its low end lifts the ball one level. Entered from the side, top or above, it sends the ball out of its low end.
4. A ramp hit from behind sends the ball back but shatters.
5. You own ten pieces, and an eleventh removes your oldest. Nothing goes in the ball's cell or next cell.
6. Breaking a piece costs a turn. Duels stay.

**Interference.** Changing one bend changes every later one. High balls pass over low walls. A glowing line shows twelve steps ahead.

**A normal turn.** You prepare a bend near their edge while they cover its exit or break it.

**Why the straight line loses.** A straight shot from the middle takes four turns. The defender walks into its column and one wall sends it back at you.

**A combination.** Blue attacks north, past y=13.
1. Early, Blue puts P at (7,11,1), low end north.
2. Blue adds S at (3,11,1), low end east, and T at (3,6,1), low end north.
3. The ball rolls west from (9,6), due to run T, S, P and out at column 7.
4. Red walks from column 3 to 7.
5. Blue, at (4,10), breaks S as the ball climbs column 3.
6. It exits at column 3 two turns later, beyond Red's reach.

**Hypothesis.** Old bends become threats, and removing one is as strong as adding one. It is wrong if a defender who only shadows the exit rarely concedes to search.

**Biggest risk.** That shadowing defender.

**In Godot.** A grid-stepped ball with a predicted line. Shattering ramps.
