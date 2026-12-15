"""Exports a macro run's main bot for the game's AI pilot (ai/), and parity cases.

    python -m rl.mexport --run macro1                 # -> ai/macro_policy.json ("kind": "macro")
    python -m rl.mexport --run macro1 --parity 24     # also ai/macro_parity_cases.json

Parity cases hold sim states in the snapshot form AiSenses gives, with what
Python computes for them (mask, observation, logits) and, for one allowed
option each, the first tick the pilot plays (keys, turn), so
tools/ai_macro_parity.gd can check the GDScript copy matches.
"""

import argparse
import json

import torch

from sim import config as C

from . import macro as M
from .export import AI, _lin
from .menv import MacroEnv
from .mnet import MacroPolicy
from .train import RUNS


def export_policy(policy: MacroPolicy) -> dict:
    return {
        "kind": "macro", "flat": _lin(policy.flat), "grid": _lin(policy.grid), "arena": _lin(policy.arena),
        "body": [_lin(policy.body[0]), _lin(policy.body[2])], "head": _lin(policy.head), "head_cat": _lin(policy.head_cat), "value": _lin(policy.value),
    }


def _snapshot(env: MacroEnv, e: int) -> dict:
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
            "item": int(m.item[e, p]), "stun_left": float(m.stun_left[e, p]), "stun_heavy": bool(m.stun_heavy[e, p]),
            "smoke_left": int(m.smoke_left[e, p]), "impulse_left": int(m.impulse_left[e, p]),
            "charging": bool(m.charge_time[e, p] >= 0),
        })
    w = m.world
    used = torch.nonzero(w.kind[e] != C.EMPTY).squeeze(1).tolist()
    used.sort(key=lambda i: int(w.seq[e, i]))  # registry order
    pieces = [[*w.cell[e, i].tolist(), int(w.kind[e, i]), int(w.rdir[e, i]), int(w.owner[e, i]), int(w.damaged[e, i])] for i in used]
    clouds = [m.cloud_base[e, k].tolist() for k in range(m.cloud_on.shape[1]) if bool(m.cloud_on[e, k])]
    mem = env.memory
    memory = [{"pos": mem.pos[e, p].tolist(), "vel": mem.vel[e, p].tolist(), "yaw": float(mem.yaw[e, p]),
               "age": float(mem.age[e, p]), "seen": bool(mem.seen[e, p])} for p in (0, 1)]
    return {"players": players, "pieces": pieces, "clouds": clouds, "memory": memory,
            "round_frac": float(env.ticks[e]) / env.round_ticks}


@torch.no_grad()
def parity_cases(policy: MacroPolicy, n: int, device) -> list:
    env = MacroEnv(n, device, seed=11)
    g = torch.Generator(device=device).manual_seed(12)
    rows = torch.ones(n, 2, dtype=torch.bool, device=device)
    obs = env.observe()
    for _ in range(25):  # wander, build and fight a little so states vary
        w = env.info["mask"].float().view(-1, M.COUNT)
        option = torch.multinomial(w, 1, generator=g).view(n, 2)
        obs, _, _, _ = env.step(option, rows)
    logits, _ = policy(obs.reshape(2 * n, -1))
    logits = logits.view(n, 2, -1)
    w = env.info["mask"].float().view(-1, M.COUNT)
    pick = torch.multinomial(w, 1, generator=g).view(n, 2)
    # Most cases pick PUSH / CHASE / RETREAT where allowed, so their break and build plans get checked.
    adv = torch.tensor(M.ADVANCE, device=device)[torch.randint(0, len(M.ADVANCE), (n, 2), generator=g, device=device)]
    adv_ok = env.info["mask"].gather(2, adv[..., None]).squeeze(2)
    lean = torch.rand(n, 2, generator=g, device=device) < 0.6
    pick = torch.where(adv_ok & lean, adv, pick)
    # Some pick a heavy swing or a grenade where allowed, so throws get checked too.
    new = torch.tensor([M.HEAVY, M.SMOKE, M.SMOKE_AT, M.IMPULSE_AT], device=device)
    nw = new[torch.randint(0, 4, (n, 2), generator=g, device=device)]
    nw_ok = env.info["mask"].gather(2, nw[..., None]).squeeze(2)
    pick = torch.where(nw_ok & (torch.rand(n, 2, generator=g, device=device) < 0.35), nw, pick)
    snaps = [_snapshot(env, e) for e in range(n)]
    last = env.last_option.clone()
    plan = env.planner.plan(env.m, env.info, pick)
    env.pilot.start(plan, env.info)
    bits, dyaw, dpitch = env.pilot.tick(env.m)
    cases = []
    for e in range(n):
        cases.append({
            "snapshot": snaps[e], "last_option": last[e].tolist(),
            "mask": env.info["mask"][e].long().tolist(),
            "obs": [[round(v, 6) for v in row] for row in obs[e].tolist()],
            "logits": [[round(v, 4) for v in logits[e, p].tolist()] for p in (0, 1)],
            "option": pick[e].tolist(), "bits": bits[e].tolist(),
            "plan": [[int(plan.aim[2 * e + p]), int(plan.press[2 * e + p]), *plan.target[2 * e + p].tolist()] for p in (0, 1)],
            "dyaw": [round(v, 6) for v in dyaw[e].tolist()], "dpitch": [round(v, 6) for v in dpitch[e].tolist()],
        })
    return cases


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--parity", type=int, default=0, help="also write this many parity cases")
    ap.add_argument("--file", default="ckpt.pt", help="checkpoint in the run folder (best.pt: the trainer's best)")
    a = ap.parse_args()
    dev = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    policy = MacroPolicy().to(dev)
    ck = torch.load(RUNS / a.run / a.file, map_location=dev, weights_only=False)
    policy.load_state_dict(ck["policy"])
    out = export_policy(policy)
    out["run"], out["update"] = a.run, ck["update"]
    (AI / "macro_policy.json").write_text(json.dumps(out, separators=(",", ":")))
    print(f"wrote {AI / 'macro_policy.json'} ({a.run}, update {ck['update']})")
    if a.parity:
        (AI / "macro_parity_cases.json").write_text(json.dumps(parity_cases(policy, a.parity, dev)))
        print(f"wrote {AI / 'macro_parity_cases.json'}")


if __name__ == "__main__":
    main()
