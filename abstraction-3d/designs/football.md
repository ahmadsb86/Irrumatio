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

# Last Man Back
**Your rearmost pole or body sets a curtain, and enemies behind it cannot catch, so dropping back switches attackers on.**

**Rules.**
1. Flat floor, 11 wide, 17 long, no building. Blue scores by catching the ball in rows 16-17, Red in rows 1-2. First to three. The conceder restarts with the ball.
2. Poles, turns, knocking and duels work as in Five Rings: five poles each, cups at height 1 to 4, one action a turn.
3. Kick from your hands, or remotely from your cup. Holding the ball, you can only kick.
4. A pass goes straight or diagonally, up to 8 cells, to your cup or body. A lob lands within 6 cells next turn, for the first body there.
5. Your curtain hangs at your standing pole or body nearest your end, never beyond halfway. Enemy cups and bodies behind it at the kick cannot catch that ball.

**Interference.** The first cup or body on a pass catches it. Bodies reach heights 1 and 2. The curtain is a visible sheet; dead cups and hands turn grey.

**A normal turn.** You open a lane while the opponent chooses between robbing, blocking and moving the curtain.

**Why the straight line loses.** Holders cannot run, and waiting at the end leaves you grey.

**A combination.**
1. Blue plants (9,16,3). It is grey.
2. Red plants (3,14,3) to cut a lane.
3. Later the ball is in Blue's (9,10,3), Blue stands at (10,14), Red at (6,14). Blue threatens a lob to (11,16).
4. Stepping up cannot grey Blue: Red's old pole holds the curtain.
5. Red drops to (8,16). The curtain follows and Blue's old cup lights.
6. Blue passes to it, above Red's reach, and scores.

**Hypothesis.** One pole changes lanes and every enemy target. Wrong if bots play the same without the curtain.

**Biggest risk.** A defender hovering near the end answers everything.

**In Godot.** Poles, a passed or lobbed ball, and a translucent curtain recalculated every turn.
