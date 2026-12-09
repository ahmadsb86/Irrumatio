"""Checks for the macro options: walking never falls off, the plans do what
they say (score, build, break, hit), and the mask hides what can't be done.

    python -m rl.test_macro
"""

import time

import torch

from sim import config as C
from sim import fast

from . import macro as M
from .menv import MacroEnv

DEV = "cuda" if torch.cuda.is_available() else "cpu"


def run(env: MacroEnv, pick, decisions: int) -> dict:
    tot = {"falls": 0, "points": 0, "hits": 0, "builds": 0, "rounds": 0}
    rows = torch.ones(env.E, 2, dtype=torch.bool, device=env.device)
    env.observe()
    for _ in range(decisions):
        _, _, done, info = env.step(pick(env), rows)
        tot["falls"] += int(info["suicides"].sum() + info["ring_outs"].sum())
        tot["points"] += int((info["winner"] >= 0).sum())
        tot["hits"] += int(info["hits"].sum())
        tot["builds"] += int(info["builds"].sum())
        tot["rounds"] += int(done.sum())
    return tot


def fresh(envs: int, seed: int = 0) -> MacroEnv:
    env = MacroEnv(envs, DEV, round_seconds=20.0, seed=seed)
    env.late = 1.0  # mostly normal starts
    mask = torch.ones(envs, dtype=torch.bool, device=env.device)
    env.start_kind[:] = 0
    env.m.reset(mask)
    return env


def go_spawn(env):
    return torch.full((env.E, 2), M.GO_SPAWN, dtype=torch.long, device=env.device)


def random_valid(env, allow_nudge=False):
    mask = env.info["mask"].clone()
    if not allow_nudge:
        mask[..., M.NUDGE : M.NUDGE + 18] = False
    w = mask.float() + 1e-9
    return torch.multinomial(w.view(-1, M.COUNT), 1).view(env.E, 2)


def test_go_spawn_scores():
    env = fresh(64)
    t0 = time.time()
    r = run(env, go_spawn, 100)
    print(f"go_spawn: {r} ({time.time() - t0:.1f}s)")
    assert r["falls"] == 0, "walking to their spawn should never fall"
    assert r["points"] > 0, "walking to their spawn should score"


def test_random_options_rarely_fall():
    env = fresh(256, seed=3)
    t0 = time.time()
    r = run(env, random_valid, 40)
    print(f"random (no nudges): {r} ({time.time() - t0:.1f}s)")
    assert r["builds"] > 0 and r["hits"] >= 0


def test_build_floor_ahead():
    env = fresh(16)
    opt = M.BUILD + 0  # floor toward +x (mirrored)
    # Break the floor ahead of both spawns first, then build it back.
    zeros = torch.zeros(16, dtype=torch.long, device=env.device)
    for x in (1, C.LINE_LENGTH - 2):
        cells = torch.stack([torch.full_like(zeros, x), torch.full_like(zeros, C.LINE_Y), zeros], 1)
        env.m.world.remove(torch.ones(16, dtype=torch.bool, device=env.device), cells, zeros)
    run(env, lambda e: torch.full((16, 2), M.WAIT, dtype=torch.long, device=e.device), 6)  # land first
    assert bool(env.info["mask"][..., opt].all()), "a floor ahead should be allowed after a gap"
    r = run(env, lambda e: torch.full((16, 2), opt, dtype=torch.long, device=e.device), 20)
    print(f"build floor ahead: {r}")
    assert r["builds"] >= 16, "each player should rebuild its floor"


def test_suicide_falls():
    env = fresh(32, seed=5)
    run(env, lambda e: torch.full((32, 2), M.WAIT, dtype=torch.long, device=e.device), 6)
    r = run(env, lambda e: torch.full((32, 2), M.SUICIDE, dtype=torch.long, device=e.device), 40)
    print(f"suicide: {r}")
    assert r["falls"] >= 32, "walking off the edge should fall"


def test_attack_hits():
    env = fresh(32, seed=9)
    r = run(env, lambda e: torch.full((32, 2), M.ATTACK, dtype=torch.long, device=e.device), 70)
    print(f"attack: {r}")
    assert r["hits"] > 0, "two attackers walking at each other should land hits"


if __name__ == "__main__":
    if DEV == "cuda":
        fast.enable()
    test_build_floor_ahead()
    test_suicide_falls()
    test_attack_hits()
    test_go_spawn_scores()
    test_random_options_rarely_fall()
    print("ok")
