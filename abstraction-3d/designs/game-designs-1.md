Whole game designs, first five. Written on paper only; none has been simulated yet.

# Sightline

**Join your home to the enemy home with pads that see each other, while each pad can also block his chain.**

**Rules.**
1. The void is 11 wide, 13 long, 4 high. Homes are pads at (5,0,2) and (5,12,2): across, along, level. There is no walking.
2. Two pads of your colour link if one sees the other along any of 26 straight or diagonal directions.
3. Each turn, ride one link, or shoot a pad up to 4 cells along a clear line. You have 9; after that, a shot reuses one you can see.
4. If your new pad leaves an enemy pad squeezed between two touching pads of yours, in line, it becomes yours. Anyone on it restarts at home. Homes never flip.
5. You win when links join both homes.

**Interference.** Links are light beams. Any pad in the way stops a beam; beams cross freely.

**A normal turn.** You extend, cut or threaten a squeeze while he picks a beam to cut.

**Why the straight line loses.** Three pads four cells apart nearly win, but one enemy pad cuts a beam. Touching pads cannot be cut, but that needs 11 and you have 9.

**A combination.**
1. Blue shoots a side pad, (2,3,2). Red shoots (5,8,2).
2. Blue shoots (5,4,2). Red rides to his pad.
3. Blue rides to the side pad. Red blocks at (5,5,2).
4. Blue shoots (5,6,2), flipping the blocker. Red shoots (8,5,2).
5. Both ride to their newest pads.
6. Red cuts the centre at (5,2,2). Blue shoots (8,9,2), which sees Red's home. The side pad still carries the chain, so Blue wins.

**Hypothesis.** Each pad is road, wall and jaw at once. It is wrong if longer search stops winning, or winning chains rarely use early pads.

**Biggest risk.** Height may offer too many detours, so the first to extend wins.

**In Godot.** Build pads that cast beams to friendly pads, plus riding. Blocking is a raycast.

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

# Timber
**In one sentence.** You cross a pit on ten shared logs that you can only stand up and topple, and every fall is at once your ride, your road, a weapon and a weight on the logs beneath.

**Rules.**
1. The pit is 9 wide and 13 long, with a ledge at each end. Each side starts with five loose logs, 4 cells long. Nobody can make more.
2. Each turn, step one cell (up at most one level, down any distance), or move the log you stand on. From its end cell, raise it upright there and ride to the top. From the top, topple it in four directions and ride to the far end.
3. A log with a log or opponent on it cannot move.
4. A toppling log lies across anything one level high and is stopped by anything taller. Whoever it hits is out for 8 turns.
5. One ball sits on a central rock. Carry it to the enemy ledge to score. Carriers can only step or drop it.
6. Touching the pit puts you out for 8 turns. You return on the free log nearest your ledge.

**Interference.** Weight holds logs down and height stops falls. Both are visible.

**A normal turn.** You raise a log to extend your road. The opponent's upright log already threatens four cells in each direction, including yours.

**Why the straight line loses.** Riding is fast, but carriers cannot ride, so a road must already exist. The opponent raises its next unweighted log: the road is gone, and that log now threatens you.

**A combination.** (column, row; Blue's ledge is row 0)
1. Blue topples A onto (4,6-9).
2. Red topples B onto (4,7-10), pinning A.
3. Blue topples C onto (6,6-9).
4. Blue climbs B, raises it at (4,10) and topples it right onto (5-8,10).
5. Red's hammer now joins C to Red's own log at (6,11-14): a complete road. A is free again.
6. Red must lift that log before Blue walks the ball home.

**Hypothesis.** Moving one log frees, pins, joins and threatens others. It is wrong if deeper search stops winning, or most logs never move twice.

**Biggest risk.** Breaking roads may be cheaper than building them, so nobody scores.

**In Godot.** Logs that raise and topple on fixed arcs, carrying riders. A preview shows where each fall lands.

# Downhill
**In one sentence.** You move only by sliding down lines strung between masts, so height is your fuel, every line runs one way, and lines cannot pass through each other.

**Rules.**
1. Eighteen fixed masts, 4 levels high, stand in a void 9 wide and 15 long. Each end has three, each holding a flag. Bring one enemy flag to any of your end masts to score.
2. Each turn, do one thing: climb one level, slide down your mast any distance, string a line, or ride a line to its lower end.
3. A line runs from where you hang to a lower level on a mast within 6 cells. Either player can ride it.
4. A line cannot pass through a mast, or within half a level of another line where they cross.
5. Each player has six lines. Stringing a seventh removes your oldest.
6. Coming down onto the opponent, by line or mast, puts them out for 8 turns.

**Interference.** Lines pass over or under each other, or they touch and cannot be strung. The oldest line looks frayed.

**A normal turn.** You string your next line while the opponent strings one through the gap you need, or climbs above your landing.

**Why the straight line loses.** Three lines reach a flag in six turns, but leave you on level 1. Your lines do not run back, and you need height to leave. Red climbs above you and drops.

**A combination.** (column, row, level; Red's end is row 15)
1. Red rides to (3,12,3) and strings R to (7,12,2).
2. Blue, at (5,10,3), finds the level 3 to 2 line to (8,15) blocked by R.
3. Blue drops to level 2, passes under R and takes the flag at (8,15,1).
4. Blue climbs two levels and rides home through (7,12,2).
5. That is the end of R. If Blue pauses to string, Red rides R and hits him, so Blue must climb first.

**Hypothesis.** One line blocks, carries and attacks, and spending lines weakens old walls. It is wrong if one route dominates, or line placement barely changes win rates.

**Biggest risk.** A guard high on the middle end mast, with lines to both neighbours, may cover all three flags.

**In Godot.** Cable riding and mast climbing. A stringing preview turns red at the exact point of contact.

# Five Rings
**Passing the ball through a ring makes it yours but gives the ball away, so you win by flipping two at once or stealing.**

**Rules.**
1. Flat 13 x 13 floor, no building. Rings (column, row, height): Blue's A (4,4,2), B (10,4,3); neutral M (7,7,2); Red's C (10,10,2), D (4,10,3). Own four to win. Ring columns cannot be entered.
2. Each player has five poles, each with a cup set at height 1 to 4 when planted.
3. Each turn: step (you may carry a pole), lift, plant, knock down or stand up a neighbouring pole, or kick. Steps resolve first.
4. Kick from your hands, or remotely from your cup, straight or diagonally to your cup or body. Holding the ball, you can only kick.
5. A completed pass flips every ring crossed. If any flipped, the opponent gets the ball in hand.
6. Knocking a pole takes its ball. Neighbours may duel for a held ball.

**Interference.** The first cup or body on the line catches the ball. Bodies reach heights 1 and 2; cups only their own height. Open lanes glow up to the blocker.

**A normal turn.** You plant one end of a lane; the opponent knocks the other or blocks the middle.

**Why the straight line loses.** Flipping the nearest ring hands over the ball, and the opponent flips one back.

**A combination.**
1. Blue plants (11,3,3), apparently useless.
2. Blue flips M, passing (7,5,2) to (7,9,2).
3. Red guards the middle with (6,8,2). Blue plants (3,11,3), standing at (2,11).
4. Red flips B, passing (10,6,3) to (10,2,3).
5. Blue kicks up into (3,11,3). Red, at (10,7), is too far away.
6. Blue kicks to (11,3,3), over Red's cup, through D and B, and wins.

**Hypothesis.** Every cup is passer, target and blocker on many lines. Wrong if deeper search does not beat shallow search.

**Biggest risk.** Endless keep-away between high cups.

**In Godot.** Poles, rings and a ball. One grid line check draws lanes.
