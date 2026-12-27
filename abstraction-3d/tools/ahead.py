"""Does looking further ahead help, and does it depend on how much the bot thinks?"""
import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
from core.arena import *
arms = [(Bot(s, h), Bot(s, 4), .5) for s in (64, 512) for h in (8, 16)]
for (a, b, _), r in zip(arms, Arena().play(arms, 200)): print(a.sims, "looks,", a.horizon, "turns ahead against 4: %.3f +- %.3f" % rate(r.a), flush=True)
