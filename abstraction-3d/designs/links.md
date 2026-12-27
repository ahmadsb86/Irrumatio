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

# Ropeball

**String solid ropes, ride them, and slide one ball along them into the enemy home.**

**Rules.**
1. The void is 11 wide, 17 long, 4 high. Homes are knots at (5,0,2) and (5,16,2); the ball starts on knot (5,8,2). Nobody walks.
2. Each turn, tie, ride or send.
3. Tie a straight or diagonal rope, 2 to 5 cells, from your knot to an empty cell or any knot. It cannot pass through any rope or knot. A tenth rope removes your oldest.
4. Ride your own rope to its other end, bringing the ball if you have it. Landing on the opponent sends him home without it. If both land together, both bounce back.
5. Send the ball along up to three of your joined ropes. An opponent on a knot it reaches catches it.
6. The ball on his home scores. Players and ball reset, ropes stay. First to 3.

**Interference.** Ropes are solid: go over or under them. Tying to an enemy knot gets you onto his route.

**A normal turn.** You add a route while he strings a rope across it or ties onto it.

**Why the straight line loses.** Ropes are tied in person, so building ahead abandons the ball, and carrying it lets him land on you.

**A combination.**
1. Blue ties (3,6,2) to (7,6,2), closing centre.
2. Later Red, at the ball, ties to (5,6,4), rides up, and ties to (5,4,2).
3. Red rides down. Blue waits at (7,6,2).
4. Red ties to Blue's home, completing a three-rope shot. Blue ties diagonally to the ball.
5. Red rides back to the arch. Blue rides to the ball.
6. Red reaches the knot as Blue carries the ball away.

**Hypothesis.** Old ropes keep shaping new routes. It is wrong if letting ropes cross barely changes results.

**Biggest risk.** Ropes may block too little in 3D, leaving a tackling race.

**In Godot.** Build solid ropes, riding, and a ball that follows them.
