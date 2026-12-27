"""Report card for one rule set: python tools/card.py [mech] [--per 256] [--sims 128] [-D NAME=VALUE ...]
Every number carries its 95% plus/minus. Needs about a minute of the graphics card."""
import argparse, json, pathlib, sys, time; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
import numpy as np
from core.arena import *
NOWALL, FLAT, NOBREAK, NARROW = 1, 2, 4, 8
def shape(m):
    """Coarse picture of the final builds: floors and ramps counted per 3x3 patch and level."""
    t = (m[..., None] >> (3 * np.arange(H))) & 7; f = (t == 1).astype(float); r = (t > 1).astype(float)
    pad = lambda q: np.pad(q, ((0, 0), (0, (-L) % 3), (0, (-W) % 3), (0, 0))); out = []
    for q in (f, r): q = pad(q); n, a, b, h = q.shape; out.append(q.reshape(n, a // 3, 3, b // 3, 3, h).sum((2, 4)))
    return np.stack(out, -1)
def variety(m):
    """Mean share of builds two matches do NOT have in common (mirror images count as the same)."""
    m = m[:200]; a = shape(m); views = [shape(q) for q in (m, m[:, :, ::-1], m[:, ::-1], m[:, ::-1, ::-1])]; n = len(m); D = np.ones((n, n))
    for v in views:
        lo = np.minimum(a[:, None], v[None]).sum((2, 3, 4, 5)); hi = np.maximum(a[:, None], v[None]).sum((2, 3, 4, 5)); D = np.minimum(D, 1 - lo / np.maximum(hi, 1))
    D = (D + D.T) / 2; row = (D.sum(1)) / (n - 1); return row.mean(), 1.96 * 2 * row.std() / n ** .5
def card(mech="base", defs=(), per=256, sims=128, hor=16, seed=1, A=None):
    A = A or Arena(mech, defs); b = Bot(sims, hor); big = Bot(4 * sims, hor)
    arms = dict(self1=(b, b, .5), self2=(b, b, .5), luck=(b, b, 1.), think=(big, b, .5), skill=(big, b, 0.), look=(b, Bot(sims, hor // 4), .5),
                build=(b, Bot(sims, hor, NOWALL | FLAT), .5), breaks=(b, Bot(sims, hor, NOBREAK), .5), wide=(b, Bot(sims, hor, NARROW), .5))
    res = dict(zip(arms, A.play(list(arms.values()), per, seed))); o = {}
    for k in ("luck", "think", "skill", "look", "build", "breaks", "wide"): o[k] = rate(res[k].a)
    S = [res["self1"], res["self2"]]; cat = lambda f: np.concatenate([f(r) for r in S])
    o["draws"] = rate(cat(lambda r: (r.win == 2) * 1.)); o["stale_end"] = rate(cat(lambda r: (r.done != 1) * 1.)); o["repeats"] = rate(cat(lambda r: r.repeats / np.maximum(r.t, 1)))
    o["turns"] = rate(cat(lambda r: r.t)); o["points"] = rate(cat(lambda r: r.score.sum(1))); o["duels"] = rate(cat(lambda r: r.duels)); o["choices"] = rate(cat(lambda r: r.choices / np.maximum(r.decisions, 1)))
    m = np.concatenate([r.map for r in S]); o["variety"] = variety(m); t = (m[..., None] >> (3 * np.arange(H))) & 7
    o["pieces"] = rate((t > 0).sum((1, 2, 3))); o["ramps"] = rate((t > 1).sum((1, 2, 3))); o["high"] = rate((t[..., 1:] > 0).sum((1, 2, 3)) / np.maximum((t > 0).sum((1, 2, 3)), 1))
    f = cat(lambda r: r.first); w = cat(lambda r: r.win); ok = (f < 2) & (w < 2); o["comeback"] = rate((f[ok] != w[ok]) * 1.) if ok.sum() > 9 else (0., 1.)
    o = {k: (round(float(a), 4), round(float(c), 4)) for k, (a, c) in o.items()}; return o, A.secs
if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("mech", nargs="?", default="base"); p.add_argument("--per", type=int, default=256); p.add_argument("--sims", type=int, default=128); p.add_argument("--hor", type=int, default=16); p.add_argument("--seed", type=int, default=1); p.add_argument("-D", action="append", default=[])
    a = p.parse_args(); o, secs = card(a.mech, a.D, a.per, a.sims, a.hor, a.seed)
    print(f"{a.mech} {a.D} sims {a.sims} horizon {a.hor}: {secs:.0f} s"); [print(f"  {k:10s} {v:8.3f} +- {e:.3f}") for k, (v, e) in o.items()]
    with open(pathlib.Path(__file__).resolve().parent.parent / "runs/cards.jsonl", "a") as f: f.write(json.dumps(dict(mech=a.mech, defs=a.D, sims=a.sims, hor=a.hor, per=a.per, seed=a.seed, secs=round(secs), card=o)) + "\n")
