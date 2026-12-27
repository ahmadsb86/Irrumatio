# Write complete game designs (writing only, build nothing, run nothing on the GPU)

Haiqa's words: "I don't want quirks. I don't want a feature. I want a whole game design, like rules. Making sliding
floors does nothing when the actual goal is just cross sides... the gameplay flow is the same. Just build to the other
side and you win, there's no strategy in that. I need core gameplay ideas like the teleports idea with interference."
Earlier: depth usually comes from "many piece-like structures that interact in a complex way", as in chess, Go,
football or soccer: each small move has a lasting, far-reaching effect on the state of the game.

## The world every design lives in
A first-person Godot game: two players, one each side, a void, 1 m cells, floors and ramps, 4 levels high. Building is
instant and free within about 1.5 m (the 8 cells around you and your own). A player walks about one cell per turn
(0.36 s). A ramp is a path from its low end and a wall from its back and sides; you can walk under floors. A piece can
be broken by a heavy hit, which costs a move. Neighbours can duel: a 50/50 toss, the loser is out for 8 turns.
A design may change or remove ANY of this: the goal, free building, what a piece is, how you move, what a duel is.
Reference: the portal game in ../abstraction/README.md. Its pieces WERE how you moved, placing one changed what every
other piece could do, and the opponent could cut your links. Haiqa liked that; the complaint was that its interference
rules were wonky, awkward and hard to make intuitive.

## What each design must be
One system: goal + pieces + how pieces interfere, from which play follows. 3 to 6 rules in total.
Hard limits: works in real 3D (height is real, things pass over and under each other); never needs enclosing or
owning an area or zone; a player understands it by looking, no text on screen; no computer-controlled soldiers;
reasonable to build in Godot; can be simulated on a grid with simultaneous turns; no economy, shop, or grenades.
Reject your own idea if: removing its new rule leaves the same game flow; running or building straight at the goal
wins; sitting still and defending wins; it is a known genre with a gimmick; or it needs a paragraph to explain why
something is blocked.

## Format, per design (plain words, full sentences, under 330 words, no hype)
# Name
**In one sentence.**
**Rules.** Numbered, complete, exact numbers.
**Interference.** What cuts, blocks or redirects what, and how you see it in 3D.
**A normal turn.** What you do, and what the opponent is doing to you at that moment.
**Why the straight line loses.** Concretely, with the counter-move.
**A combination.** One 4 to 6 step sequence, with positions, in which an early piece matters much later.
**Hypothesis.** Why it gets deep, and what in the simulation would prove it wrong.
**Biggest risk.** The degenerate strategy you fear most.
**In Godot.** What is new to build, in two sentences.

Write 5 or more candidates privately, attack each one as an opponent looking for the cheapest win, and save only the best TWO to
the file you were given. Reply with two lines per design: name, the one sentence, and your honest score out of 10.
