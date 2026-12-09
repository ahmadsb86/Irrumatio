"""The fixed test set: the trained policy against each scripted bot.

    python -m rl.eval --run test30 [--rounds 256]

Plays one normal-start round per env (no curriculum starts, no shaping)
against each bot, the policy on a random side, and prints win / draw / loss
and event counts per bot. Results go to runs/<run>/eval.json.
"""

import argparse
import json

import torch

from sim import fast

from . import bots as B
from .env import NORMAL, Env
from .net import Policy
from .pool import Pool
from .train import RUNS

EVENTS = ("hits", "slams", "kills", "ring_outs", "suicides", "builds_used", "builds")


@torch.no_grad()
def evaluate(policy: Policy, rounds: int, device, round_seconds: float = 20.0, seed: int = 7) -> dict:
    kinds = len(B.NAMES)
    E = rounds * kinds
    env = Env(E, device, round_seconds, seed=seed)
    env.shaping, env.suicide = 0.0, 0.0
    env.start_kind[:] = NORMAL
    env.m.reset()
    env.ticks[:] = 0
    pool = Pool(E, device, seed=seed)
    pool.opp = torch.arange(E, device=device) % kinds
    pool.side = torch.randint(0, 2, (E,), device=device)
    finished = torch.zeros(E, dtype=torch.bool, device=device)
    winner = torch.full((E,), -1, dtype=torch.long, device=device)
    events = {k: torch.zeros(E, device=device) for k in EVENTS}
    side = pool.side.clone()
    obs = env.observe()
    while not bool(finished.all()):
        a, _, _ = policy.act(obs.reshape(2 * E, -1))
        a = a.view(E, 2, 5)
        pool.opponent_actions(env.m, obs, a)
        obs, _, done, info = env.step(a)
        live = ~finished
        for k in EVENTS:
            v = info[k]
            if v.dim() == 2:  # per player: count the policy's own
                v = v.gather(1, side[:, None]).squeeze(1)
            events[k] += torch.where(live, v.float(), 0.0)
        winner = torch.where(live & done, info["winner"], winner)
        finished |= done
    out = {}
    for kind in range(kinds):
        sel = pool.opp == kind
        n = int(sel.sum())
        w = int((sel & (winner == side)).sum())
        dr = int((sel & (winner < 0)).sum())
        row = {"rounds": n, "win": w / n, "draw": dr / n, "loss": (n - w - dr) / n}
        row.update({k: round(float(events[k][sel].sum()) / n, 3) for k in EVENTS})
        out[B.NAMES[kind]] = row
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--rounds", type=int, default=256)
    a = ap.parse_args()
    dev = torch.device("cuda")
    fast.enable()
    policy = Policy().to(dev)
    ck = torch.load(RUNS / a.run / "ckpt.pt", map_location=dev, weights_only=False)
    policy.load_state_dict(ck["policy"])
    res = evaluate(policy, a.rounds, dev)
    for name, row in res.items():
        print(f"{name:8s} win {row['win']:.2f} draw {row['draw']:.2f} loss {row['loss']:.2f} | "
              + " ".join(f"{k} {row[k]}" for k in EVENTS))
    (RUNS / a.run / "eval.json").write_text(json.dumps({"update": ck["update"], "results": res}, indent=1))


if __name__ == "__main__":
    main()
