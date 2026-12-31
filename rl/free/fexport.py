"""Exports a free run's bot for the game's AI pilot (ai/), and parity cases.

    python -m rl.free.fexport --run free1                # -> ai/free_policy.json ("kind": "free")
    python -m rl.free.fexport --run free1 --parity 24    # also ai/free_parity_cases.json

Parity cases hold compiled-sim states in the snapshot form AiFreeSenses gives
(plus the plan and memory the observation used), with what the sim computed
for them (observation, mask), the network's logits, and the first tick the
pilot plays for one allowed choice, so tools/ai_free_parity.gd can check the
GDScript copy matches.
"""

import argparse
import ctypes
import json

import numpy as np
import torch

from ..export import AI, _lin
from ..train import RUNS
from .fenv import HEADS, FreeEnv
from .fnet import FreePolicy


def export_policy(policy: FreePolicy) -> dict:
    return {
        "kind": "free", "flat": _lin(policy.flat), "local": _lin(policy.local), "arena": _lin(policy.arena),
        "body": [_lin(policy.body[0]), _lin(policy.body[2])], "heads": _lin(policy.heads),
        "head_n": policy.head_n,
    }


def _snapshot(env: FreeEnv, e: int, probe: np.ndarray) -> dict:
    a = env.m.arrays()
    quota = env.m.world.quota[e]
    f = lambda name, p: float(a[name][e, p])  # noqa: E731
    players = []
    for p in (0, 1):
        pr = probe[e * 2 + p]
        players.append({
            "pos": a["pos"][e, p].tolist(), "vel": a["vel"][e, p].tolist(),
            "yaw": f("yaw", p), "pitch": f("pitch", p), "on_floor": bool(a["on_floor"][e, p]),
            "grounded": f("grounded", p), "health": f("health", p), "quota": int(quota[p]),
            "can_attack": bool(a["can_attack"][e, p]), "kb_timer": f("kb_timer", p),
            "respawn_left": f("respawn_left", p), "pending": bool(a["pending"][e, p]),
            "item": int(a["item"][e, p]), "stun_left": f("stun_left", p), "stun_heavy": bool(a["stun_heavy"][e, p]),
            "smoke_left": int(a["smoke_left"][e, p]), "impulse_left": int(a["impulse_left"][e, p]),
            "has_bat": bool(a["has_bat"][e, p]), "charge_time": f("charge_time", p),
            "charge_item": int(a["charge_item"][e, p]), "eye": [float(v) / 1e6 for v in pr[5:8]],
            "bat_fly": bool(a["bat_fly"][e, p]), "gren_fly": bool(a["gren_fly"][e, p].any()),
            "points": int(a["points"][e, p]),
        })
    used = [i for i in range(a["w_kind"].shape[1]) if int(a["w_kind"][e, i]) != 0]
    used.sort(key=lambda i: int(a["w_seq"][e, i]))  # registry order
    pieces = [[*a["w_cell"][e, i].tolist(), int(a["w_kind"][e, i]), int(a["w_rdir"][e, i]),
               int(a["w_owner"][e, i]), int(a["w_damaged"][e, i])] for i in used]
    clouds = [a["cloud_base"][e, k].tolist() for k in range(a["cloud_on"].shape[1]) if bool(a["cloud_on"][e, k])]
    memory = [{"pos": a["mem_pos"][e, p].tolist(), "vel": a["mem_vel"][e, p].tolist(), "yaw": f("mem_yaw", p),
               "age": f("mem_age", p), "seen": bool(a["mem_seen"][e, p])} for p in (0, 1)]
    return {"players": players, "pieces": pieces, "clouds": clouds, "memory": memory}


def _sparse(row: torch.Tensor) -> list:
    nz = torch.nonzero(row).squeeze(1)
    return [[int(i), int(row[i])] for i in nz.tolist()]


@torch.no_grad()
def parity_cases(policy: FreePolicy, n: int, device) -> list:
    env = FreeEnv(n, seed=11, threads=1, device=device)
    env.configure(target_points=7, max_seconds=200.0, random_start=0.5)
    g = torch.Generator(device=device).manual_seed(12)
    obs = env.observe()
    for _ in range(40):  # wander, build and fight so states vary
        actions, _, _ = policy.act(obs)
        env.step(actions)
        obs = env.observe()
    logits, _ = policy(obs)
    pick = []
    for lp in policy.dist(logits):
        pick.append(torch.multinomial(lp.exp(), 1, generator=g)[:, 0])
    pick = torch.stack(pick, 1).to(torch.int32).cpu().contiguous()
    probe = np.zeros((env.N, 8), dtype=np.int64)
    env.lib.fb_probe.argtypes = [ctypes.c_void_p] * 3
    env.lib.fb_first_tick.argtypes = [ctypes.c_void_p] * 6
    env.lib.fb_probe(env.m.h, env.fb, probe.ctypes.data)
    bits = np.zeros(env.N, dtype=np.int64)
    dyaw = np.zeros(env.N, dtype=np.float64)
    dpitch = np.zeros(env.N, dtype=np.float64)
    env.lib.fb_first_tick(env.m.h, env.fb, pick.data_ptr(), bits.ctypes.data, dyaw.ctypes.data, dpitch.ctypes.data)
    flat, local, arena, mask = (obs[k].cpu() for k in ("flat", "local", "arena", "mask"))
    cases = []
    for e in range(n):
        snap = _snapshot(env, e, probe)
        for p in (0, 1):
            i = e * 2 + p
            pr = probe[i]
            snap["game"] = {"target_points": 7, "max_seconds": 200.0, "ticks": int(pr[4])}
            cases.append({
                "snapshot": snap, "me": p, "has_tgt": bool(pr[0]), "tgt": pr[1:4].tolist(),
                "flat": [round(v, 6) for v in flat[i].tolist()], "local": _sparse(local[i]), "arena": _sparse(arena[i]),
                "mask": mask[i].long().tolist(), "logits": [round(v, 4) for v in logits[i].tolist()],
                "pick": pick[i].tolist(), "bits": int(bits[i]), "dyaw": round(float(dyaw[i]), 6),
                "dpitch": round(float(dpitch[i]), 6),
            })
    return cases


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--parity", type=int, default=0, help="also write parity cases from this many matches")
    ap.add_argument("--file", default="best.pt", help="checkpoint in the run folder")
    a = ap.parse_args()
    dev = torch.device("cuda" if torch.cuda.is_available() else "cpu")
    ck = torch.load(RUNS / a.run / a.file, map_location=dev, weights_only=False)
    policy = FreePolicy(ck["sizes"]).to(dev)
    policy.load_state_dict(ck["net"] if "net" in ck else ck["main"]["net"])  # best.pt or ckpt.pt
    policy.eval()
    out = export_policy(policy)
    out["run"], out["update"] = a.run, ck.get("update", "?")
    text = json.dumps(out, separators=(",", ":"))
    assert text.startswith('{"kind":"free"')  # AiFreeNet.is_free reads the first bytes
    (AI / "free_policy.json").write_text(text)
    print(f"wrote {AI / 'free_policy.json'} ({a.run}, update {out['update']}, {len(text) / 1e6:.1f} MB)")
    if a.parity:
        (AI / "free_parity_cases.json").write_text(json.dumps(parity_cases(policy, a.parity, dev)))
        print(f"wrote {AI / 'free_parity_cases.json'}")


if __name__ == "__main__":
    assert len(HEADS) == 8
    main()
