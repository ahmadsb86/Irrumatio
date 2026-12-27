"""How far should the bot look? Each depth plays the bot that looks 4 turns ahead."""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
from core.arena import *
a = Arena(); arms = [(Bot(64, h), Bot(64, 4), .5) for h in (1, 2, 3, 6)]
for (x, b, _), r in zip(arms, a.play(arms, 200)): print(x.sims, "looks,", x.horizon, "turns ahead against 4: %.3f +- %.3f" % rate(r.a), "turns", r.t.mean(), flush=True)
print("%.0f s" % a.secs)
