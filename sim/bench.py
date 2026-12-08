"""Throughput of the sim: env-steps per second on CPU and GPU.

    python -m sim.bench --envs 1024 4096 --steps 200 --device cuda
"""

import argparse
import time

import torch

from .match import Match


def bench(envs: int, steps: int, device: str) -> float:
    m = Match(envs, device=device)
    m.reset()
    g = torch.Generator(device="cpu").manual_seed(0)
    # Random held keys (walk / strafe / jump) and small turns, plus rare presses.
    bits = torch.randint(0, 32, (steps, envs, 2), generator=g)
    press = torch.rand(steps, envs, 2, generator=g)
    bits |= torch.where(press < 0.02, 64, torch.where(press < 0.04, 32, 0))
    dyaw = torch.randn(steps, envs, 2, generator=g) * 0.02
    dpitch = torch.randn(steps, envs, 2, generator=g) * 0.01
    bits, dyaw, dpitch = bits.to(device), dyaw.to(device), dpitch.to(device)
    for t in range(5):  # warm-up
        m.full_step(bits[t], dyaw[t], dpitch[t])
    if device.startswith("cuda"):
        torch.cuda.synchronize()
    t0 = time.perf_counter()
    for t in range(steps):
        m.full_step(bits[t], dyaw[t], dpitch[t])
    if device.startswith("cuda"):
        torch.cuda.synchronize()
    return envs * steps / (time.perf_counter() - t0)


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--envs", type=int, nargs="+", default=[256, 1024, 4096])
    ap.add_argument("--steps", type=int, default=100)
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    args = ap.parse_args()
    for n in args.envs:
        rate = bench(n, args.steps, args.device)
        print(f"{args.device} envs {n:6d}: {rate:12,.0f} env-steps/s  ({rate / 165:,.0f}x one real-time match)")


if __name__ == "__main__":
    main()
