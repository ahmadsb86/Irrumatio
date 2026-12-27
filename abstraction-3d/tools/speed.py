import sys, pathlib; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
from core.arena import *
a = Arena()
for n, mt in ((512, 20), (2048, 20), (6144, 20), (2048, 200)):
    a.chunk = 64; r = a.play([(Bot(64), Bot(64), .5)], n, maxt=mt)[0]; print(n, mt, "%.1fs" % a.secs, "launches", a.turns, "M turns/s %.0f" % (r.t.sum() * 128 * 16 / a.secs / 1e6), a.chunk, flush=True)
