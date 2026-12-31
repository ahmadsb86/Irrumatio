"""Quick checks: python -m bot.check

The fast build plays bit for bit like the plain one; script against script, so the partners
can be seen to play; nothing a bot sees is broken; and the speed."""

import time

import numpy as np

from . import env as B

NAMES = ["net", "idle", "rush", "camp", "hunt", "miner", "thrower", "impulse", "teleport", "breaker", "smoker", "gate", "lane", "noise"]


def random_actions(rng, e):
    s = e.size
    tops = [s["MOVES"], s["JUMPS"], 2, s["USES"], s["YAWS"], s["PITCHES"]]
    return np.stack([rng.integers(0, t, (e.E, 2)) for t in tops], -1).astype(np.int32)


def same_builds() -> None:
    plain = B.build(B.OUT.with_name("irr_bot_plain.dll"), [])
    envs = [B.BotEnv(256, seed=5), B.BotEnv(256, seed=5, lib_path=plain)]
    for e in envs:
        e.style[:] = np.arange(256) % 14
        e.settings(practice=0.8)
        e.reset()
    rng = np.random.default_rng(0)
    for t in range(600):
        a = random_actions(rng, envs[0])
        for e in envs:
            e.threads(1 if False else 8)
            e.settings(practice=0.8, from_bank=0.0)
            e.step(a)
        x, y = envs[0].match.arrays(), envs[1].match.arrays()
        for k in x:
            if x[k].tobytes() != y[k].tobytes():
                raise SystemExit(f"the fast build differs at choice {t} in {k}")
    print("fast build = plain build, bit for bit, 600 choices x 256 matches")


def partners() -> None:
    """Each script as player 2 against a standing player, a minute and a half of full match."""
    n = 32
    e = B.BotEnv(14 * n)
    e.style[:] = np.repeat(np.arange(14), n)
    e.settings(practice=0.0, delays=0.0, match_steps=2700)
    e.reset()
    e.settings(practice=0.0, delays=0.0, match_steps=1350)
    act = np.zeros((e.E, 2, 6), np.int32)
    act[..., 5] = 10
    wins, caps, uses = np.zeros(14), np.zeros(14), np.zeros((14, 22), int)
    for t in range(1350):
        e.step(act)
        for bad in ("vec",):
            assert np.isfinite(e.obs[bad]).all()
        wins += (e.done == 2).reshape(14, n).sum(1)
        caps += e.rew[:, 1, 1].clip(0).reshape(14, n).sum(1)
        for s in range(14):
            uses[s] += np.bincount(e.did[s * n:(s + 1) * n, 1], minlength=22)
    a = e.match.arrays()
    for s in range(1, 14):
        print(f"{NAMES[s]:9s} wins {wins[s] / n:5.2f}  captures {caps[s] / n:5.2f}  uses {uses[s].tolist()}")


def speed() -> None:
    for envs in (2048, 6144):
        e = B.BotEnv(envs)
        e.settings()
        e.reset()
        rng = np.random.default_rng(0)
        acts = [random_actions(rng, e) for _ in range(8)]
        for t in range(16):
            e.step(acts[t % 8])
        t0 = time.perf_counter()
        for t in range(32):
            e.step(acts[t % 8])
        dt = time.perf_counter() - t0
        print(f"{envs} matches: {envs * 64 / dt:,.0f} choices/s, vec {e.vec_used}, pieces {(e.match.arrays()['w_kind'] > 0).sum(1).mean():.0f}")


if __name__ == "__main__":
    same_builds()
    partners()
    speed()
