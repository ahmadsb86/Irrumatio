"""Exports a trained policy for the game's AI pilot (ai/), and parity cases.

    python -m rl.export --run test30                 # -> ai/policy.json
    python -m rl.export --run test30 --parity 24     # also ai/parity_cases.json

policy.json holds every layer as {"w": [[...] per output], "b": [...]}.
parity_cases.json holds sim states in the snapshot form AiObs reads, with the
observation and action logits the Python code computes for them, so
tools/ai_parity.gd can check the GDScript copy gives the same numbers.
"""

import argparse
import json
from pathlib import Path

import torch

from sim import config as C

from . import spaces as S
from .env import Env
from .net import Policy
from .train import RUNS

AI = Path(__file__).resolve().parent.parent / "ai"


def _lin(layer: torch.nn.Linear) -> dict:
    return {"w": [[round(v, 6) for v in row] for row in layer.weight.tolist()], "b": [round(v, 6) for v in layer.bias.tolist()]}


def export_policy(policy: Policy) -> dict:
    return {
        "flat": _lin(policy.flat), "grid": _lin(policy.grid),
        "body": [_lin(policy.body[0]), _lin(policy.body[2])],
        "heads": [_lin(h) for h in policy.heads], "value": _lin(policy.value),
    }


def _snapshot(env: Env, e: int) -> dict:
    m = env.m
    players = []
    for p in (0, 1):
        players.append({
            "pos": m.pos[e, p].tolist(), "vel": m.vel[e, p].tolist(),
            "yaw": float(m.yaw[e, p]), "pitch": float(m.pitch[e, p]),
            "on_floor": bool(m.on_floor[e, p]), "grounded": float(m.grounded[e, p]),
            "health": float(m.health[e, p]), "quota": int(m.world.quota[e, p]),
            "can_attack": bool(m.can_attack[e, p]), "build_equipped": bool(m.build_equipped[e, p]),
            "last_ramp": bool(m.last_build[e, p] == C.RAMP), "kb_timer": float(m.kb_timer[e, p]),
            "respawn_left": float(m.respawn_left[e, p]), "pending": bool(m.pending[e, p]),
        })
    w = m.world
    used = w.kind[e] != C.EMPTY
    pieces = [[*w.cell[e, i].tolist(), int(w.kind[e, i]), int(w.rdir[e, i])] for i in torch.nonzero(used).squeeze(1).tolist()]
    return {
        "players": players, "pieces": pieces,
        "round_frac": float(env.ticks[e]) / env.round_ticks, "last_action": env.last_action[e].tolist(),
    }


@torch.no_grad()
def parity_cases(policy: Policy, n: int, device) -> list:
    env = Env(n, device, seed=11)
    g = torch.Generator(device=device).manual_seed(12)
    for _ in range(40):  # wander, build and swing a little so states vary
        a = torch.stack([torch.randint(0, k, (n, 2), generator=g, device=device) for k in S.HEADS], -1)
        env.step(a)
    obs = env.observe()
    cases = []
    for e in range(n):
        logits, value = policy(obs[e])
        cases.append({
            "snapshot": _snapshot(env, e), "obs": [[round(v, 6) for v in row] for row in obs[e].tolist()],
            "logits": [[[round(v, 5) for v in lg[p].tolist()] for lg in logits] for p in (0, 1)],
        })
    return cases


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--parity", type=int, default=0, help="also write this many parity cases")
    a = ap.parse_args()
    dev = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    policy = Policy().to(dev)
    ck = torch.load(RUNS / a.run / "ckpt.pt", map_location=dev, weights_only=False)
    policy.load_state_dict(ck["policy"])
    out = export_policy(policy)
    out["run"], out["update"] = a.run, ck["update"]
    (AI / "policy.json").write_text(json.dumps(out, separators=(",", ":")))
    print(f"wrote {AI / 'policy.json'} ({a.run}, update {ck['update']})")
    if a.parity:
        (AI / "parity_cases.json").write_text(json.dumps(parity_cases(policy, a.parity, dev)))
        print(f"wrote {AI / 'parity_cases.json'}")


if __name__ == "__main__":
    main()
