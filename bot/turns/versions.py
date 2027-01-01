"""A version of the game is a file in versions/: a name, one line on the idea, and the numbers it changes."""
import json, pathlib, torch
DIR = pathlib.Path(__file__).resolve().parent / "versions"
# In the order of rules.h, where each is explained.
BASE = dict(builds=2, fly=3, solid=0, bricks=0, every=0, mint=0, wide=0, life=0, pads=0, leaps=0, up=2, slow=0, lunge=0, wait=0, drop=0, goal=0, hold=0, levels=4, cool=0, spare2=0)
def names(): return sorted((f.stem for f in DIR.glob("*.json")), key=lambda n: (n != "base", n))
def read(name): d = json.loads((DIR / f"{name}.json").read_text()); bad = set(d["set"]) - set(BASE); assert not bad, bad; return d
def row(name): return list({**BASE, **read(name)["set"]}.values())
def sets(*names): return torch.tensor([row(n) for n in names], dtype=torch.uint8)
