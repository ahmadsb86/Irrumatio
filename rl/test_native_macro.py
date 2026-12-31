"""Parity of the C++ macro bot (sim/cpp/rl/, rl/nmenv.py) with the Python one
(rl/macro.py, pilot.py, mobs.py, bots.py), and a benchmark.

    PYTHONPATH=. python -m rl.test_native_macro [--envs 256] [--rounds 6] [--bench]

States come from a NativeMatch played with random options; each check copies
the native state into a Python sim.match.Match and sight.Memory and compares
what both compute from the same state: the option mask and planner info, the
plan of random valid options, the pilot's keys / turn tick by tick (the
Python match is re-synced from the native one every tick, so physics
differences don't leak in), the observation and the scripted bots' actions.
"""

import argparse
import time

import torch

from sim import native, sight
from sim.match import Match

from . import bots as BOTS
from . import macro as M
from . import mobs
from . import spaces as S
from .nmenv import NativeMacroEnv
from .pilot import Pilot

LIB = native.SRC / "build" / "irr_rl_agent.dll"


def to_python(env: NativeMacroEnv, pm: Match | None = None):
    """The native state copied into a Python Match and Memory (same field names)."""
    nm = env.m
    if pm is None:
        pm = Match(env.E, "cpu", slots=nm.world.kind.shape[1], line=True)
    for name, a in nm.arrays().items():
        if name.startswith("w_"):
            if not hasattr(pm.world, name[2:]):
                continue
            setattr(pm.world, name[2:], torch.from_numpy(a.copy()).to(getattr(pm.world, name[2:]).dtype))
        elif not name.startswith("mem_") and hasattr(pm, name) and torch.is_tensor(getattr(pm, name)):
            setattr(pm, name, torch.from_numpy(a.copy()).to(getattr(pm, name).dtype))
    pm.world.quota = nm.world.quota.to(pm.world.quota.dtype)
    mem = sight.Memory(pm)
    mem.pos, mem.vel = nm.mem_pos.clone(), nm.mem_vel.clone()
    mem.yaw, mem.age, mem.seen = nm.mem_yaw.clone(), nm.mem_age.clone(), nm.mem_seen.clone()
    return pm, mem


def pick_options(mask: torch.Tensor, g: torch.Generator) -> torch.Tensor:
    """A random valid option per row, each allowed category equally likely."""
    E = mask.shape[0]
    flat = mask.reshape(-1, M.COUNT)
    cat = M.category(torch.arange(M.COUNT))
    w = torch.zeros_like(flat, dtype=torch.float32)
    for c in range(len(M.CATEGORIES)):
        sel = cat == c
        n = (flat[:, sel]).sum(1, keepdim=True).clamp(min=1)
        w[:, sel] = flat[:, sel].float() / n
    return torch.multinomial(w + 1e-12 * (w.sum(1, keepdim=True) == 0), 1, generator=g).view(E, 2)


def diff(name: str, a, b, tol: float = 0.0, out: dict = None) -> int:
    a, b = torch.as_tensor(a), torch.as_tensor(b)
    if a.dtype == torch.bool or b.dtype == torch.bool:
        a, b = a.long(), b.long()
    bad = (a.double() - b.double()).abs() > tol
    rows = bad.reshape(bad.shape[0], -1).any(1) if bad.dim() else bad.view(1)
    n = int(rows.sum())
    if out is not None:
        out[name] = out.get(name, 0) + n
    return n


def check_observe(env, pm, mem, planner, out):
    info = planner.observe(pm, mem)
    ni = env.info
    B = env.E * 2
    diff("mask", info["mask"].reshape(B, -1), ni["mask"].reshape(B, -1), out=out)
    diff("reach", info["reach"].reshape(B, -1), ni["reach"].reshape(B, -1), out=out)
    diff("node", info["node"], ni["node"], out=out)
    diff("from_me", info["from_me"].reshape(B, -1), ni["from_me"].reshape(B, -1), out=out)
    diff("throw_hold", info["throw_hold"], ni["throw_hold"], out=out)
    diff("throw_pitch", info["throw_pitch"], ni["throw_pitch"], 1e-5, out=out)
    for k, (goal, ok) in info["goals"].items():
        diff("goals", ok, env.rl.goal_ok.reshape(B, -1)[:, _slot(k)], out=out)
        diff("goals", torch.where(ok[:, None], goal, 0), torch.where(ok[:, None], env.rl.goal.reshape(B, -1, 3)[:, _slot(k)], 0),
             out=out)
    return info


def _slot(opt: int) -> int:
    order = [M.ATTACK, M.ATTACK + 1, M.ATTACK + 2, M.HEAVY] + [M.BREAK + i for i in range(3)]
    order += [M.BUILD + i for i in range(8)] + list(M.ADVANCE)
    return order.index(opt)


def check_obs(env, pm, mem, info, obs, out):
    py = mobs.observe(pm, env.ticks.float() / env.round_ticks, env.last_option, info, mem)
    bad = (py - obs).abs() > 1e-5
    out["obs"] = out.get("obs", 0) + int(bad.reshape(env.E * 2, -1).any(1).sum())
    if bad.any():
        idx = bad.reshape(-1, mobs.SIZE).any(0).nonzero().squeeze(1)[:8].tolist()
        out.setdefault("obs_cols", set()).update(idx)


def check_plan(env, pm, info, planner, option, out):
    plan = planner.plan(pm, info, option)
    env.begin(option)
    rl, B = env.rl, env.E * 2
    f = lambda t, *s: t.reshape(B, *s)  # noqa: E731
    diff("plan.goal", plan.goal, f(rl.p_goal, 3), out=out)
    diff("plan.offset", plan.offset, f(rl.p_offset, 3), 1e-6, out=out)
    diff("plan.walk", plan.walk, f(rl.p_walk), out=out)
    diff("plan.to_goal", plan.to_goal.reshape(B, -1), f(rl.p_to_goal, 637), out=out)
    diff("plan.aim", plan.aim, f(rl.p_aim), out=out)
    diff("plan.point", plan.point, f(rl.p_point, 3), 1e-6, out=out)
    diff("plan.press", plan.press, f(rl.p_press), out=out)
    diff("plan.target", plan.target, f(rl.p_target, 3), out=out)
    diff("plan.nudge", plan.nudge, f(rl.p_nudge), out=out)
    diff("plan.nudge_vec", info["nudge_vec"], f(rl.p_nudge_vec, 3), 1e-6, out=out)
    diff("plan.jump", plan.jump, f(rl.p_jump), out=out)
    diff("plan.stop", plan.stop_near_opp, f(rl.p_stop), out=out)
    diff("plan.throw", plan.throw, f(rl.p_throw), out=out)
    return plan


def check_pilot(env, pm, info, plan, out):
    """18 ticks: Python's pilot on the re-synced state vs the native pilot, then a native step."""
    pilot = Pilot("cpu")
    pilot.start(plan, info)
    rows = torch.ones(env.E, 2, dtype=torch.uint8)
    for k in range(M.DECISION_TICKS):
        pm, _ = to_python(env, pm)
        bits, dyaw, dpitch = pilot.tick(pm)
        env.lib.nrl_ticks(env.m.h, env.rl.h, k, k + 1, rows.data_ptr(), None, None, env.last_action.data_ptr(),
                          env.last_hit.data_ptr(), env.ticks.data_ptr(), env.clock)
        env.clock += 1
        diff("pilot.bits", bits, env.rl.t_bits, out=out)
        diff("pilot.dyaw", dyaw, env.rl.t_dyaw, 1e-5, out=out)
        diff("pilot.dpitch", dpitch, env.rl.t_dpitch, 1e-5, out=out)
        out["pilot.rows"] = out.get("pilot.rows", 0) + env.E * 2


def check_bots(env, out, g):
    """Old-style scripted bots: the first tick's action and inputs."""
    pm, _ = to_python(env)
    kinds = torch.randint(0, len(BOTS.NAMES), (env.E, 2), generator=g)
    want = torch.zeros(env.E, 2, 5, dtype=torch.long)
    for kd in range(len(BOTS.NAMES)):
        for p in (0, 1):
            a = BOTS.act(kd, pm, p)
            want[:, p] = torch.where((kinds[:, p] == kd)[:, None], a, want[:, p])
    dec = S.Decoder("cpu")
    rows = torch.zeros(env.E, 2, dtype=torch.uint8)
    env.begin(torch.zeros(env.E, 2, dtype=torch.long))
    env.lib.nrl_ticks(env.m.h, env.rl.h, 0, 1, rows.data_ptr(), kinds.contiguous().data_ptr(), None,
                      env.last_action.data_ptr(), env.last_hit.data_ptr(), env.ticks.data_ptr(), env.clock)
    env.clock += 1
    diff("bots.action", want.reshape(-1, 5), env.last_action.reshape(-1, 5), out=out)
    diff("bots.bits", (dec.held(want) | dec.pressed(want)).reshape(-1), env.rl.t_bits.reshape(-1), out=out)
    diff("bots.dyaw", dec.look(want)[0].reshape(-1), env.rl.t_dyaw.reshape(-1), 1e-7, out=out)
    out["bots.rows"] = out.get("bots.rows", 0) + env.E * 2


def check_stood(env, out):
    """Env._builds_stood_on (Python) vs the C++ one, from the same state."""
    from .env import Env

    keep = (env.stood.clone(), env.seen_seq.clone(), env.build_bonus.clone())
    want = Env._builds_stood_on(env)
    py = (env.stood.clone(), env.build_bonus.clone())
    env.stood.copy_(keep[0])
    env.seen_seq = keep[1].clone()
    env.build_bonus.copy_(keep[2])
    got = env._builds_stood_on()
    diff("stood_on", want, got, out=out)
    diff("stood_on", py[0], env.stood, out=out)
    diff("stood_on", py[1], env.build_bonus, out=out)


class _Tap:
    """A stand-in recorder: makes the env run tick by tick."""

    def tick(self, m, memory=None):
        pass

    def end_rounds(self, done, winner=None):
        pass


def check_paths(envs: int, decisions: int = 30, seed: int = 5) -> int:
    """Scripted bots in C++ (low_kinds), via a Python low() callback (chunks of
    REPEAT ticks) and tick by tick (recorder): the same games, bit for bit."""
    g = torch.Generator().manual_seed(seed)
    a, b, c = (NativeMacroEnv(envs, seed=seed, lib_path=LIB) for _ in range(3))
    c.recorder = _Tap()
    macro = torch.rand(envs, 2, generator=g) < 0.6
    kinds = torch.where(macro, -1, torch.randint(0, len(BOTS.NAMES), (envs, 2), generator=g))

    def low():
        out = torch.zeros(envs, 2, 5, dtype=torch.long)
        for kd in range(len(BOTS.NAMES)):
            for p in (0, 1):
                sel = kinds[:, p] == kd
                out[sel, p] = BOTS.act(kd, b.m, p)[sel]
        return out

    for e in (a, b, c):
        e.observe_cpu()
    for _ in range(decisions):
        opt = pick_options(a.info["mask"], g)
        a.step(opt, macro, low_kinds=kinds)
        b.step(opt, macro, low=low)
        c.step(opt, macro, low_kinds=kinds)
    bad = 0
    for name in ("pos", "vel", "yaw", "health", "points", "hits"):
        x = getattr(a.m, name)
        bad += int((x != getattr(b.m, name)).sum() + (x != getattr(c.m, name)).sum())
    bad += int((a.last_action != b.last_action).sum() + (a.last_action != c.last_action).sum())
    print(f"[paths] C++ bots vs low() chunks vs tick by tick: {bad} differing values", flush=True)
    return bad


def parity(envs: int, rounds: int, seed: int = 0) -> dict:
    g = torch.Generator().manual_seed(seed)
    env = NativeMacroEnv(envs, seed=seed, lib_path=LIB)
    env.start_probs = [0.25, 0.25, 0.25, 0.25]
    env.start_round(torch.ones(envs, dtype=torch.bool))
    planner = M.Planner("cpu")
    out: dict = {}
    obs = env.observe_cpu()
    for r in range(rounds):
        for _ in range(int(torch.randint(3, 25, (1,), generator=g))):  # play on to a new state
            env.step(pick_options(env.info["mask"], g), torch.ones(envs, 2, dtype=torch.bool))
        obs = env.observe_cpu()  # (ages the memory by 0: the same state again)
        pm, mem = to_python(env)
        info = check_observe(env, pm, mem, planner, out)
        check_obs(env, pm, mem, info, obs, out)
        option = pick_options(env.info["mask"], g)
        plan = check_plan(env, pm, info, planner, option, out)
        check_pilot(env, pm, info, plan, out)
        env.observe_cpu()
        check_bots(env, out, g)
        check_stood(env, out)
        env.observe_cpu()
        print(f"[parity] round {r + 1}/{rounds}: " + " ".join(f"{k}={v}" for k, v in out.items() if k != "obs_cols"), flush=True)
    return out


def bench(envs: int, decisions: int, threads: int = 0) -> float:
    env = NativeMacroEnv(envs, seed=1, threads=threads, lib_path=LIB)
    g = torch.Generator().manual_seed(1)
    rows = torch.ones(envs, 2, dtype=torch.bool)
    env.observe_cpu()
    env.step(pick_options(env.info["mask"], g), rows)
    dt, c0 = 0.0, env.clock
    for _ in range(decisions):  # env.step only (the random picks are slow Python)
        opt = pick_options(env.info["mask"], g)
        t0 = time.time()
        env.step(opt, rows)
        dt += time.time() - t0
    tps = (env.clock - c0) * envs / dt
    print(f"[bench] native {envs} envs: {decisions * envs / dt:,.0f} decisions/s (per match), {tps:,.0f} match-ticks/s", flush=True)
    return tps


def bench_old(envs: int, decisions: int) -> None:
    from .menv import MacroEnv

    if not torch.cuda.is_available():
        print("[bench] no cuda: old MacroEnv skipped")
        return
    env = MacroEnv(envs, "cuda", seed=1)
    rows = torch.ones(envs, 2, dtype=torch.bool, device="cuda")
    env.observe()
    g = torch.Generator().manual_seed(1)
    env.step(pick_options(env.info["mask"].cpu(), g).cuda(), rows)
    torch.cuda.synchronize()
    t0, c0 = time.time(), env.clock
    for _ in range(decisions):
        env.step(pick_options(env.info["mask"].cpu(), g).cuda(), rows)
    torch.cuda.synchronize()
    dt = time.time() - t0
    print(f"[bench] old MacroEnv cuda {envs} envs: {decisions * envs / dt:,.0f} decisions/s, "
          f"{(env.clock - c0) * envs / dt:,.0f} match-ticks/s", flush=True)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--envs", type=int, default=256)
    ap.add_argument("--rounds", type=int, default=6)
    ap.add_argument("--bench", action="store_true")
    ap.add_argument("--build", action="store_true", help="rebuild the test DLL first")
    a = ap.parse_args()
    if a.build or not LIB.exists():
        native.build(LIB, force=True)
    out = parity(a.envs, a.rounds)
    out["paths"] = check_paths(min(a.envs, 128))
    bad = {k: v for k, v in out.items() if not k.endswith("rows") and k != "obs_cols" and v}
    print("[parity] mismatching rows:", bad or "none", "| obs columns:", sorted(out.get("obs_cols", []))[:20])
    if a.bench:
        for n in (1024, 4096):
            bench(n, 20)
        for n in (1024, 4096):
            bench_old(n, 3)


if __name__ == "__main__":
    main()
