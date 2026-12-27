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
def lasting(A, b, states=400, reps=16, at=80, seed=5):
    """Take one piece away mid-match: how far does the chance to score next move? Two independent halves cancel the sampling noise."""
    b = Bot(b.sims // 2, b.horizon); g = A.g; r = A.play([(b, b, .5)], states, seed, maxt=at)[0]; S = r.S; t = g.alloc(states * S); ok = g.alloc(4 * states); g.put(t, r.raw); g.run("kknock", (states + 63) // 64, 64, t, states, seed, ok)
    cut = np.frombuffer(g.get(t, states * S), np.uint8).reshape(states, S); org = np.frombuffer(r.raw, np.uint8).reshape(states, S); good = (np.frombuffer(g.get(ok, 4 * states), np.int32) == 1) & (r.done == 0)
    p = MAP + 18; org, cut = org.copy(), cut.copy(); org[:, p:p + 2] = cut[:, p:p + 2] = 2   # both one point from winning, so the next point ends it
    start = np.concatenate([np.repeat(org, reps, 0), np.repeat(cut, reps, 0)]).tobytes(); q = A.play([(b, b, .5)], 2 * states * reps, seed + 1, start=start)[0]
    w = np.where(q.win == 2, .5, (q.win == 0) * 1.).reshape(2, states, reps)[:, good]; d = w[1] - w[0]; h = reps // 2; x = d[:, :h].mean(1) * d[:, h:].mean(1); m = x.mean(); e = 1.96 * x.std() / len(x) ** .5
    v = max(m, 0) ** .5; return v, max(m + e, 0) ** .5 - v
WEIGHTS = dict(depth=.25, builds=.25, lasting=.15, fresh=.15, luck=.10, choices=.05, comeback=.05)
def fun(o):
    """0..100. Each part goes from 0 (bad) to 1 (as good as we would want), then a weighted product.
    lasting starts at -.05 because its noise is about .04: a zero must not sink the whole score."""
    v = {k: a for k, (a, _) in o.items()}; c = lambda x, lo, hi: min(1, max(.02, (x - lo) / (hi - lo)))
    p = dict(depth=(c(v["think"], .5, .8) * c(v["look"], .5, .7)) ** .5, builds=(c(v["variety"], .2, .8) * c(v["build"], .5, .9)) ** .5, lasting=c(v["lasting"], -.05, .2),
             fresh=(1 - v["stale_end"]) * (1 - v["repeats"]) + 1e-3, luck=(c(1 - v["luck"], 0, .35) * c(v["skill"], .2, .7)) ** .5, choices=c(v["choices"], 1, 4), comeback=c(v["comeback"], 0, .3))
    return 100 * float(np.prod([p[k] ** w for k, w in WEIGHTS.items()])), p
def spread(o, n=400):
    """95% plus/minus of the fun score, from the plus/minus of its parts."""
    g = np.random.default_rng(0); x = [fun({k: (a + g.normal() * e / 1.96, e) for k, (a, e) in o.items()})[0] for _ in range(n)]; return float(1.96 * np.std(x))
def card(mech="base", defs=(), per=256, sims=128, hor=4, seed=1, A=None):
    A = A or Arena(mech, defs); b = Bot(sims, hor); big = Bot(4 * sims, hor)
    arms = dict(self1=(b, b, .5), self2=(b, b, .5), luck=(b, b, 1.), think=(big, b, .5), skill=(big, b, 0.), look=(b, Bot(sims, 1), .5), further=(Bot(sims, 2 * hor), b, .5),
                build=(b, Bot(sims, hor, NOWALL | FLAT), .5), breaks=(b, Bot(sims, hor, NOBREAK), .5), wide=(b, Bot(sims, hor, NARROW), .5))
    res = dict(zip(arms, A.play(list(arms.values()), per, seed))); o = {}
    for k in ("luck", "think", "skill", "look", "further", "build", "breaks", "wide"): o[k] = rate(res[k].a)
    S = [res["self1"], res["self2"]]; cat = lambda f: np.concatenate([f(r) for r in S])
    o["draws"] = rate(cat(lambda r: (r.win == 2) * 1.)); o["stale_end"] = rate(cat(lambda r: (r.done != 1) * 1.)); o["repeats"] = rate(cat(lambda r: r.repeats / np.maximum(r.t, 1)))
    o["turns"] = rate(cat(lambda r: r.t)); o["points"] = rate(cat(lambda r: r.score.sum(1))); o["duels"] = rate(cat(lambda r: r.duels)); o["choices"] = rate(cat(lambda r: r.choices / np.maximum(r.decisions, 1)))
    m = np.concatenate([r.map for r in S]); o["variety"] = variety(m); t = (m[..., None] >> (3 * np.arange(H))) & 7
    o["pieces"] = rate((t > 0).sum((1, 2, 3))); o["ramps"] = rate((t > 1).sum((1, 2, 3))); o["high"] = rate((t[..., 1:] > 0).sum((1, 2, 3)) / np.maximum((t > 0).sum((1, 2, 3)), 1))
    f = cat(lambda r: r.first); w = cat(lambda r: r.win); ok = (f < 2) & (w < 2); o["comeback"] = rate((f[ok] != w[ok]) * 1.) if ok.sum() > 9 else (0., 1.)
    t1 = A.secs; o['lasting'] = lasting(A, b, seed=100 + seed); A.secs += t1
    o = {k: (round(float(a), 4), round(float(c), 4)) for k, (a, c) in o.items()}; return o, A.secs
if __name__ == "__main__":
    p = argparse.ArgumentParser(); p.add_argument("mech", nargs="?", default="base"); p.add_argument("--per", type=int, default=256); p.add_argument("--sims", type=int, default=128); p.add_argument("--hor", type=int, default=4); p.add_argument("--seed", type=int, default=1); p.add_argument("-D", action="append", default=[])
    a = p.parse_args(); o, secs = card(a.mech, a.D, a.per, a.sims, a.hor, a.seed)
    print(f"{a.mech} {a.D} sims {a.sims} horizon {a.hor}: {secs:.0f} s"); [print(f"  {k:10s} {v:8.3f} +- {e:.3f}") for k, (v, e) in o.items()]; f, parts = fun(o); print(f"FUN {f:.0f} / 100 ", {k: round(x, 2) for k, x in parts.items()})
    with open(pathlib.Path(__file__).resolve().parent.parent / "runs/cards.jsonl", "a") as f: f.write(json.dumps(dict(mech=a.mech, defs=a.D, sims=a.sims, hor=a.hor, per=a.per, seed=a.seed, secs=round(secs), card=o)) + "\n")
