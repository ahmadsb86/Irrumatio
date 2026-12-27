# Timber
**In one sentence.** You cross a pit on eight shared logs, and each log you topple is your ride, a road, a weapon and a weight on the logs beneath.

**Rules.**
1. The pit is 9 wide and 13 long, with a ledge at each end. Each side starts with four logs, 4 cells long, in columns 2, 4, 6 and 8.
2. Each turn, step one cell (up at most one level), or move the log you stand on. From its end, raise it there and ride up. From the top, topple it any of four ways and ride to the far end.
3. A log with a log or opponent on it cannot move.
4. A toppling log lies across anything one level high; anything taller stops it. Whoever it hits is out for 8 turns.
5. Carry the ball from the central rock to the enemy ledge. Carriers can only step or drop it.
6. Touching the pit also puts you out. You return on the free log nearest your ledge.

**Interference.** You see weight holding logs down and height stopping falls.

**A normal turn.** You raise a log to extend your road while the opponent's upright log threatens you.

**Why the straight line loses.** Carriers cannot ride, so a road must already exist. The opponent raises its next unweighted log, which breaks the road and threatens you.

**A combination.** (column, row; Blue's ledge is row 1)
1. Blue topples A onto (4,6-9).
2. Red topples B onto (4,7-10), pinning A.
3. Blue topples C onto (6,6-9).
4. Blue crosses the rock onto B, raises it at (4,10) and topples it right onto (5-8,10).
5. Red's weapon now joins C to Red's log at (6,11-14), which Red must lift before Blue brings the ball.

**Hypothesis.** One move frees, pins, joins and threatens. It is wrong if deeper search stops winning.

**Biggest risk.** Breaking roads may be too cheap, so nobody scores.

**In Godot.** Logs swing on fixed arcs, carrying riders. A preview shows each landing.

# Downhill
**In one sentence.** You slide down lines strung between masts, so height is fuel, every line runs one way, and lines block each other.

**Rules.**
1. Eighteen fixed masts, 4 levels high, stand in a void 9 wide and 15 long. Each end has three, each with a flag. Bring one enemy flag to your end.
2. Each turn, do one thing: climb one level, slide down your mast, string a line, or ride a line to its lower end.
3. A line runs from where you hang to a lower level on a mast within 6 cells. Either player can ride it.
4. A line cannot pass through a mast, or within half a level of another line where they cross.
5. Each player has six lines. Stringing a seventh removes your oldest.
6. Coming down onto the opponent puts them out for 8 turns.

**Interference.** Lines visibly clear each other or touch. The oldest looks frayed.

**A normal turn.** You string a line while the opponent blocks your next gap or climbs above your landing.

**Why the straight line loses.** Three lines reach a flag in six turns but leave you on level 1. Your lines do not run back, so you must climb. Red gets above you and drops.

**A combination.** (column, row, level; Red's end is row 15)
1. Red, at (3,12,3), strings R to (7,12,2).
2. Blue, at (5,10,3), finds the line to (8,15,2) blocked by R.
3. Blue drops to level 2, passes under R and takes the flag at (8,15,1).
4. Blue climbs two levels and rides home through (7,12,2).
5. That is the end of R. If Blue pauses there to string, Red rides R and hits him.

**Hypothesis.** One line blocks, carries and attacks, and new lines cost old walls. It is wrong if one route dominates.

**Biggest risk.** One guard high on the middle end mast may cover all three flags.

**In Godot.** Cable riding and mast climbing. A preview turns red where lines touch.
