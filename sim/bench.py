"""Throughput of the compiled sim: env-steps per second.

    python -m sim.bench --envs 1024 4096
"""

import argparse
import time

import torch

from .native import NativeMatch


def bench(envs: int, steps: int, threads: int) -> float:
    m = NativeMatch(envs, threads=threads, line=True)  # the old line, so numbers compare with earlier runs
    g = torch.Generator(device="cpu").manual_seed(0)
    # Random held keys (walk / strafe / jump) and small turns, plus rare presses.
    bits = torch.randint(0, 32, (steps, envs, 2), generator=g)
    press = torch.rand(steps, envs, 2, generator=g)
    bits |= torch.where(press < 0.02, 64, torch.where(press < 0.04, 32, 0))
    dyaw = (torch.randn(steps, envs, 2, generator=g) * 0.02).double()
    dpitch = (torch.randn(steps, envs, 2, generator=g) * 0.01).double()
    m.run(bits[:5], dyaw[:5], dpitch[:5])  # warm-up
    t0 = time.perf_counter()
    m.run(bits, dyaw, dpitch)  # one call: all ticks of every match
    return envs * steps / (time.perf_counter() - t0)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--envs", type=int, nargs="+", default=[256, 1024, 4096])
    ap.add_argument("--steps", type=int, default=100)
    ap.add_argument("--threads", type=int, default=0, help="CPU threads (0 = all)")
    args = ap.parse_args()
    for n in args.envs:
        rate = bench(n, args.steps, args.threads)
        print(f"envs {n:6d}: {rate:12,.0f} env-steps/s  ({rate / 165:,.0f}x one real-time match)")


if __name__ == "__main__":
    main()
