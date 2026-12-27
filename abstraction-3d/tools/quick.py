import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
from core.arena import *
a = Arena(); print("sizes", a.g.S, a.g.R, a.g.N)
for A, B, n, k in [(Bot(64), Bot(64), 512, .5), (Bot(256), Bot(64), 512, .5)]:
    r = a.play(A, B, n, k); print(A, B, "A wins %.3f +- %.3f" % rate(r.a), "score", r.score.mean(0), "turns", r.t.mean(), "duels", r.duels.mean(), "capped", r.capped.mean(), "secs %.1f" % a.secs, a.chunk, "pieces", ((r.map[..., None] >> (3 * np.arange(5))) & 7 > 0).sum((1, 2, 3)).mean())
