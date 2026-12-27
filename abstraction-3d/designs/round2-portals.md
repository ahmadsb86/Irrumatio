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

# Snapline
**In one sentence.** You trail a stretchy cord from home, and solid things push it into longer routes until it snaps and pulls you back.

**Rules.** (column, row, level)
1. The void is 9 by 19, 4 levels. Homes are posts at (5,1,1) and (5,19,1). Reach the enemy's end row, still tied to home, to win.
2. Each turn, step, plant or lift a neighbouring post, break a neighbouring piece, or ride your cords to a tied post. Also build one floor or ramp beside you. A thirteenth piece removes your oldest.
3. Your cord runs to your last post. Standing beside another ties the two together. You have three; they float, unbreakable.
4. Cords take the shortest open route, counted in cells along, across, up and down. Over 6, they snap for good.
5. A snap pulls you to your last post still tied to home. Posts beyond stay, untied, until you return.

**Interference.** Ramps, floors, posts and bodies, even yours, push cords aside. Cords pass through each other, and redden as they stretch.

**A normal turn.** You advance or shorten a weak cord while he builds beside another.

**Why the straight line loses.** One ramp in a straight cord of 5 makes it 7, and it snaps. Bent cords can survive one, but cost steps.

**A combination.**
1. Blue ties home to P (6,6,1), length 6.
2. Red, passing, ramps (5,3,1). The cord shifts into column 6, still 6 long.
3. Blue ties Q (6,11,1), then plants R (7,15,1) from row 16. Meanwhile Red rides to his old post (7,8,1), landing at (7,7,1).
4. Red steps twice, to (7,5,1), and ramps (6,4,1).
5. The first cord now needs 8. It snaps, and Blue flies home from row 18.

**Hypothesis.** Harmless old pieces become half of later cuts. Wrong if snaps rarely use old pieces.

**Biggest risk.** Detours may be too easy in 3D, leaving a race.

**In Godot.** Cords drawn along grid shortest paths. Posts, riding and the pull back.