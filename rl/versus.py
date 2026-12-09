"""Test set for a macro run: its main bot against the scripted bots and against an
old-style run (night1), normal starts, no shaping, the macro bot on a random side.

    python -m rl.versus --run macro1 --old night1 [--rounds 256]

Prints win / draw / loss and the macro bot's events per opponent; writes
runs/<run>/versus.json.
"""

import argparse
import json

import torch

from sim import fast

from . import bots as B
from .env import NORMAL
from .menv import MacroEnv
from .mnet import MacroPolicy
from .net import Policy
from .train import RUNS

EVENTS = ("hits", "slams", "kills", "ring_outs", "suicides", "builds_used", "builds")


@torch.no_grad()
def evaluate(policy: MacroPolicy, old: Policy | None, rounds: int, device, seed: int = 7) -> dict:
    names = list(B.NAMES) + (["old"] if old is not None else [])
    E = rounds * len(names)
    env = MacroEnv(E, device, 20.0, seed=seed)
    env.shaping, env.suicide = 0.0, 0.0
    env.start_kind[:] = NORMAL
    env.m.reset()
    env.ticks[:] = 0
    kind = torch.arange(E, device=device) % len(names)
    side = torch.randint(0, 2, (E,), device=device, generator=torch.Generator(device=device).manual_seed(seed))
    me = torch.arange(2, device=device)[None, :] == side[:, None]  # (E, 2) the macro bot's slot
    finished = torch.zeros(E, dtype=torch.bool, device=device)
    winner = torch.full((E,), -1, dtype=torch.long, device=device)
    events = {k: torch.zeros(E, device=device) for k in EVENTS}
    obs = env.observe()

    def low():
        out = torch.zeros(E, 2, 5, dtype=torch.long, device=device)
        for k, n in enumerate(names):
            for p in (0, 1):
                sel = (kind == k) & (side != p)
                if not bool(sel.any()):
                    continue
                if n == "old":
                    lo = env.observe_low()
                    a, _, _ = old.act(lo[sel, p], greedy=False)
                    out[sel, p] = a
                else:
                    out[sel, p] = B.act(k, env.m, p)[sel]
        return out

    while not bool(finished.all()):
        a, _, _ = policy.act(obs.reshape(2 * E, -1))
        option = a.view(E, 2)
        obs, _, done, info = env.step(option, me, low=low)
        live = ~finished
        for k in EVENTS:
            v = info[k]
            if v.dim() == 2:
                v = v.gather(1, side[:, None]).squeeze(1)
            events[k] += torch.where(live, v.float(), 0.0)
        winner = torch.where(live & done, info["winner"], winner)
        finished |= done
    out = {}
    for k, n in enumerate(names):
        sel = kind == k
        cnt = int(sel.sum())
        w = int((sel & (winner == side)).sum())
        dr = int((sel & (winner < 0)).sum())
        row = {"rounds": cnt, "win": w / cnt, "draw": dr / cnt, "loss": (cnt - w - dr) / cnt}
        row.update({e: round(float(events[e][sel].sum()) / cnt, 3) for e in EVENTS})
        out[n] = row
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--old", default=None, help="an old-style run to play against (e.g. night1)")
    ap.add_argument("--rounds", type=int, default=256)
    a = ap.parse_args()
    dev = torch.device("cuda")
    fast.enable()
    policy = MacroPolicy().to(dev)
    ck = torch.load(RUNS / a.run / "ckpt.pt", map_location=dev, weights_only=False)
    policy.load_state_dict(ck["policy"])
    old = None
    if a.old:
        old = Policy().to(dev)
        old.load_state_dict(torch.load(RUNS / a.old / "ckpt.pt", map_location=dev, weights_only=False)["policy"])
    res = evaluate(policy, old, a.rounds, dev)
    for name, row in res.items():
        print(f"{name:8s} win {row['win']:.2f} draw {row['draw']:.2f} loss {row['loss']:.2f} | "
              + " ".join(f"{k} {row[k]}" for k in EVENTS))
    (RUNS / a.run / "versus.json").write_text(json.dumps({"update": ck["update"], "old": a.old, "results": res}, indent=1))


if __name__ == "__main__":
    main()
