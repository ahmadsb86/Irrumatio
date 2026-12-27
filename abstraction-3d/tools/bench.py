"""Report cards for several variants in a row: python tools/bench.py --per 160 base cap28 ... Results also go to runs/cards.jsonl."""
import argparse, json, pathlib, sys; ROOT = pathlib.Path(__file__).resolve().parent.parent; sys.path[:0] = [str(ROOT), str(ROOT / "tools")]
from card import card, fun, spread
p = argparse.ArgumentParser(); p.add_argument("mechs", nargs="+"); p.add_argument("--per", type=int, default=160); p.add_argument("--sims", type=int, default=128); p.add_argument("--hor", type=int, default=4); p.add_argument("--seed", type=int, default=11)
a = p.parse_args(); K = ("luck", "think", "skill", "look", "further", "build", "breaks", "variety", "lasting", "stale_end", "repeats", "comeback", "choices", "points", "duels", "pieces")
print("variant    FUN  " + " ".join(f"{k[:9]:>10s}" for k in K), flush=True)
for m in a.mechs:
    o, s = card(m, (), a.per, a.sims, a.hor, a.seed); f, parts = fun(o)
    print(f"{m:10s} {f:4.0f}±{spread(o):<3.0f} " + " ".join(f"{v:6.2f}{'±' if K[i] not in ('points','duels','pieces') else ' '}{e:<3.2f}".replace("±0.", "±.").rjust(10) for i, (v, e) in enumerate(o[k] for k in K)) + f"  {s:.0f}s", flush=True)
    with open(ROOT / "runs/cards.jsonl", "a") as h: h.write(json.dumps(dict(mech=m, sims=a.sims, hor=a.hor, per=a.per, seed=a.seed, secs=round(s), fun=round(f, 1), pm=round(spread(o), 1), parts=parts, card=o)) + "\n")
