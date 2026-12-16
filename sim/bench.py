"""Throughput of the sim: env-steps per second on CPU and GPU.

    python -m sim.bench --envs 1024 4096 --steps 200 --device cuda
    python -m sim.bench --native --envs 1024 4096     # the compiled sim (sim/native.py)
"""

import argparse
import time

import torch

from .graph import GraphStep
from .match import Match


def bench(envs: int, steps: int, device: str, graph: bool) -> float:
    m = Match(envs, device=device, line=True)  # the old line, so numbers compare with earlier runs
    m.reset()
    run = GraphStep(m).step if graph else m.full_step
    g = torch.Generator(device="cpu").manual_seed(0)
    # Random held keys (walk / strafe / jump) and small turns, plus rare presses.
    bits = torch.randint(0, 32, (steps, envs, 2), generator=g)
    press = torch.rand(steps, envs, 2, generator=g)
    bits |= torch.where(press < 0.02, 64, torch.where(press < 0.04, 32, 0))
    dyaw = torch.randn(steps, envs, 2, generator=g) * 0.02
    dpitch = torch.randn(steps, envs, 2, generator=g) * 0.01
    bits, dyaw, dpitch = bits.to(device), dyaw.to(device), dpitch.to(device)
    for t in range(5):  # warm-up (and compile)
        run(bits[t], dyaw[t], dpitch[t])
    if device.startswith("cuda"):
        torch.cuda.synchronize()
    t0 = time.perf_counter()
    for t in range(steps):
        run(bits[t], dyaw[t], dpitch[t])
    if device.startswith("cuda"):
        torch.cuda.synchronize()
    return envs * steps / (time.perf_counter() - t0)


def bench_native(envs: int, steps: int, threads: int) -> float:
    from .native import NativeMatch

    m = NativeMatch(envs, threads=threads, line=True)
    g = torch.Generator(device="cpu").manual_seed(0)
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
    ap.add_argument("--device", default="cuda" if torch.cuda.is_available() else "cpu")
    ap.add_argument("--graph", action="store_true", help="replay the step as a CUDA graph (slower until kernels are fused)")
    ap.add_argument("--compile", action="store_true", help="fuse the hot kernels (sim/fast.py, needs Triton)")
    ap.add_argument("--native", action="store_true", help="the compiled sim on the CPU")
    ap.add_argument("--threads", type=int, default=0, help="--native: CPU threads (0 = all)")
    args = ap.parse_args()
    if args.native:
        for n in args.envs:
            rate = bench_native(n, args.steps, args.threads)
            print(f"native envs {n:6d}: {rate:12,.0f} env-steps/s  ({rate / 165:,.0f}x one real-time match)")
        return
    if args.compile:
        from . import fast

        fast.enable()
    graph = args.device.startswith("cuda") and args.graph
    for n in args.envs:
        rate = bench(n, args.steps, args.device, graph)
        print(f"{args.device}{' graph' if graph else ''} envs {n:6d}: {rate:12,.0f} env-steps/s  ({rate / 165:,.0f}x one real-time match)")


if __name__ == "__main__":
    main()
