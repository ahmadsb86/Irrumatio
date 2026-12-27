"""Plays many whole matches at once on the graphics card. Every arm is one bot A against one bot B with its
own toss luck; all arms run together in one batch, and seats swap every other game."""
import ctypes as C, os, time
from dataclasses import dataclass
import numpy as np
from .gpu import Gpu
@dataclass
class Bot:
    sims: int = 128; horizon: int = 4; ban: int = 0; c: float = 0.25
    def raw(s): return np.array([s.sims, s.horizon, s.ban], np.int32).tobytes() + np.float32(s.c).tobytes()
W, L, H = int(os.environ.get("GRID_W", 11)), int(os.environ.get("GRID_L", 17)), 5   # board size: set GRID_W / GRID_L before starting
MAP = W * L * 4
class Arena:
    def __init__(self, mech="base", defs=(), cpu=True):
        from .cpu import Cpu   # the processor finishes a report many times sooner: single long matches do not hold it up
        self.g = (Cpu if cpu else Gpu)(mech, (*defs, *([f"W={W}", f"L={L}"] if (W, L) != (11, 17) else []))); self.chunk = 2000000000 if cpu else 64
    def play(self, arms, per=256, seed=1, maxt=900, log=0, start=None):
        """arms: list of (A, B, toss). Returns one Result per arm. Matches still going after maxt turns count as they stand."""
        g = self.g; g.free(); n = per * len(arms); cap = max(max(a.sims, b.sims) for a, b, _ in arms) + 2; tabn = 1
        while tabn < cap * 2: tabn *= 2
        st = g.alloc(n * g.S); rc = g.alloc(n * g.R); rng = g.alloc(n * 12); nodes = g.alloc(n * cap * int(g.N)); tab = g.alloc(n * tabn * 2); pg = g.alloc(n * g.P); g.put(pg, bytes(n * int(g.P))); fd = g.alloc(n * g.F)
        sd = g.alloc(32 * len(arms)); ts = g.alloc(4 * len(arms)); lv = g.alloc(4 * n); dn = g.alloc(n); lg = g.alloc(n * log * 16) if log else C.c_uint64(0)
        g.put(sd, b"".join(a.raw() + b.raw() for a, b, _ in arms)); g.put(ts, np.array([t for *_, t in arms], np.float32)); g.run("kinit", (n + 63) // 64, 64, st, rc, rng, n, seed)
        if start is not None: g.put(st, start)
        live = np.arange(n, dtype=np.int32); g.put(lv, live); t0 = time.time(); t = 0
        while len(live):
            m = len(live); c0 = time.time(); g.run("krun", (m + 63) // 64, 64, st, rc, pg, fd, nodes, tab, rng, m, cap, tabn, sd, ts, self.chunk, maxt, lg, log, lv, per); dt = time.time() - c0; t += 1
            if self.chunk > 1e9: pass
            elif dt > .2: self.chunk = max(16, int(self.chunk * .7))      # short bursts keep the desktop smooth
            elif dt < .1 and self.chunk < 20000: self.chunk = int(self.chunk * 1.4)
            if t % 4 == 0 or self.chunk > 1e9: g.run("kdone", (n + 63) // 64, 64, st, n, dn, maxt); live = np.nonzero(np.frombuffer(g.get(dn, n), np.uint8) == 0)[0].astype(np.int32); len(live) and g.put(lv, live)
        self.secs = time.time() - t0; self.turns = t
        S, R = int(g.S), int(g.R); a, b = g.get(st, n * S), g.get(rc, n * R); l = g.get(lg, n * log * 16) if log else None
        return [Result(a[i * per * S:(i + 1) * per * S], b[i * per * R:(i + 1) * per * R], per, S, R, l and l[i * per * log * 16:(i + 1) * per * log * 16], log) for i in range(len(arms))]
class Result:
    def __init__(s, st, rc, n, S, R, log, logt):
        s.raw = st; a = np.frombuffer(st, np.uint8).reshape(n, S); p = MAP + 18; s.S = S
        s.map = np.frombuffer(a[:, :MAP].tobytes(), np.uint32).reshape(n, L, W)
        s.score = a[:, p:p + 2].astype(int); s.done = a[:, p + 2].astype(int); s.t = np.frombuffer(a[:, p + 4:p + 6].tobytes(), np.uint16).astype(int)
        r = np.frombuffer(rc, np.uint8).reshape(n, R); h = np.frombuffer(r[:, :12].tobytes(), np.uint16).reshape(n, 6).astype(int)
        s.duels, s.points, s.repeats, _, s.first, s.capped = h.T; q = np.frombuffer(r[:, 12:20].tobytes(), np.uint32).reshape(n, 2); s.choices, s.decisions = q.T.astype(float)
        d = s.score[:, 0] - s.score[:, 1]; s.win = np.where(d == 0, 2, np.where(d > 0, 0, 1)); seat = np.arange(n) & 1; s.a = np.where(s.win == 2, .5, (s.win == seat).astype(float))
        s.log = np.frombuffer(log, np.uint64).reshape(n, logt, 2) if log else None
def rate(x):
    x = np.asarray(x, float); n = len(x); return x.mean(), 1.96 * max(x.std(), .5 / n ** .5) / n ** .5
