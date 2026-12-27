Attack on game-designs-1.md. "Checked" means a small throwaway script confirmed it; everything else is argued on paper.

# Sightline
**Exploit (checked).** Links have no range limit, so one pad at (5,4,2) sees both homes and wins on turn 1. In the design's own combination, Red's first pad already wins. With links capped at 4 cells, Blue still wins by turn 3 against every Red reply, even if Red sees each move first. He shoots (5,4,2), rides to it, then finishes at (5,8,2), (1,8,2) or (9,8,2). One pad cannot cut three routes. Red can do the same, so good play is a turn 3 tie.

**Fix.** Cap links at 4 cells, and win by riding into the enemy home, not by linking to it. The search then found no forced win within 5 turns. Longer is untested.

**Missing rules, proposed answers.**
- Do homes link? Yes, for both colours, but never directly to each other. They stop beams and count as jaws for their owner.
- Both shoot the same cell: neither pad appears, both turns are spent.
- Order: shots land, squeezes flip together, then rides resolve. A cut beam cancels the ride.
- Mutual squeeze: both flip. No chain flips.
- Reusing an occupied pad: forbidden.
- Bodies never block.
- Both arrive home together: draw.

# Last Touch
**Exploit (checked).** Cage the ball. Ramps at (4,1), (4,2), (5,2), (5,1) on level 1, low ends north, east, south, west, send it round forever: every entry is from the side, so nothing shatters. It touches no ring. Four of your eight pieces freeze the game whenever you are behind.

**Second problem.** Needing four of five rings means holding any two is a permanent draw. A 45 second search over fixed layouts of up to eight ramps and floors, unopposed, never lit more than three.

**Fix.** Every ramp shatters after one touch, replacing the special case for hits from behind. Win with three rings, not four.

**Missing rules, proposed answers.**
- Starting direction: north or south. If "touch a ring" includes diagonals, no ramp is legal anywhere on row 5 at level 1, so an east-west ball can never be turned (checked).
- "Touch" means sharing a face.
- Player movement and build reach are never stated: one step per turn, build in the 8 neighbours.
- Both build in one cell: neither appears.
- Order: build and break, then two ball steps, checking rings after each.
- Players never block the ball.
- The ball starts colourless.

# Timber
**Exploit (checked for reach).** Stand on an upright log at (5,11). It can topple onto (1-4,11) or (6-9,11), so it covers the whole of row 11. A carrier must step across that row, so the guard waits, then topples. Both guard: nobody scores.

**Second hole.** The defender simply lifts the last log of any road.

**Fix.** Make the pit 11 wide. One upright then leaves at least two columns open, so the guard must commit to a side. This may not end the stalemate; simulate it first.

**The combination is illegal.** In step 2 Red rides B to its far end, so Red stands on B and Blue cannot raise it in step 4 unless Red leaves.

**Missing rules, proposed answers.**
- Starting logs: five flat, pointing forward from each ledge, at columns 1, 3, 5, 7, 9.
- Order: steps, then raises, then topples. A topple hits whoever is in its cells after steps.
- Two topples crossing: both stop upright.
- Blocked topple: illegal, not partial.
- Ball dropped, or carrier hit: it stays on that log, or returns to the rock if over the pit.
- No free log on return: appear on the ledge.

# Downhill
**Exploit.** Guard from the middle end mast. Climb to level 4 and string a line to level 1 on each neighbour: 5 turns from level 1. The fastest raid takes 6 turns and lands low. The thief must climb and ride to leave. The guard needs one ride or slide to hit him. He climbs back before the thief returns. Both guard, and it ends 0-0.

**Second hole.** Red's raiding lines run downhill to Blue's end, so they are Blue's free ride home.

**Fix.** Put the end masts 7 apart, on a wider board. Lines reach only 6, so no guard can string directly to a neighbour.

**Missing rules, proposed answers.**
- The other twelve mast positions: must be listed; everything depends on them.
- Starting place: middle end mast, level 1.
- Lines meeting at one mast: allowed at any level.
- Two crossing lines strung together: neither appears.
- Order: string, then climb and slide, then ride.
- "Coming down onto" means ending at, or sliding past, his level on that mast.
- Flag of a downed carrier: returns to its mast.
- Return point: middle end mast, level 1.

# Five Rings
**Exploit (checked for lines).** A, M and C share one diagonal at height 2. Blue leaves the ball in a cup at (5,5,2), walks to (11,11) and kicks it to himself. That flips M and C and wins. Red has the mirror kick through M and A.

**Stalemate.** One enemy cup at (8,8,2) blocks that kick. Then a leader can pass between two height 4 cups forever, or simply hold the ball. The main answer is a duel: a coin toss for the ball and 8 free turns.

**Fix.** Start with Red's cup at (8,8,2) and Blue's at (6,6,2). A pole falls when the ball leaves it, which ends free keep-away. A holder must kick or lose the ball to the opponent.

**Missing rules, proposed answers.**
- Who starts with the ball? Neither: it rests in ring M, and a neighbour may take it. Ties: toss.
- Own ring crossed: stays yours.
- Hand height: 1 or 2, kicker's choice.
- Pass caught by the enemy: flips nothing.
- Knock and kick on the same pole: the kick goes first.
- Ball awarded to a player who is out: he gets it on return.
- Poles block walking.
