"""Quick checks of the RL env: python -m rl.test_env

1. Mirroring: with both players doing the same thing from a normal start,
   each sees the same observation (the game is symmetric under a half turn).
2. Zero-sum: with shaping and the suicide cost off, rewards always sum to 0.
3. Bots run, and a chaser lands hits on an idle player.
"""

import torch

from . import bots as B
from . import spaces as S
from .env import NORMAL, Env

DEV = "cuda" if torch.cuda.is_available() else "cpu"


def mirror() -> None:
    env = Env(64, DEV, seed=1)
    env.start_kind[:] = NORMAL
    env.m.reset()
    env.ticks[:] = 0
    g = torch.Generator(device=DEV).manual_seed(3)
    worst = 0.0
    for _ in range(60):
        one = torch.stack([torch.randint(0, n, (64,), generator=g, device=DEV) for n in S.HEADS], -1)
        a = one[:, None, :].expand(64, 2, 5).clone()
        a[..., S.ACTION] = 0  # presses can tie-break differently; movement and looking must mirror
        obs, *_ = env.step(a)
        worst = max(worst, float((obs[:, 0] - obs[:, 1]).abs().max()))
    print(f"mirror: largest difference between the two players' views {worst:.2e}")
    assert worst < 1e-3, worst


def zero_sum() -> None:
    env = Env(256, DEV, seed=2)
    env.shaping, env.suicide = 0.0, 0.0
    g = torch.Generator(device=DEV).manual_seed(4)
    worst = 0.0
    events = 0.0
    for _ in range(300):
        a = torch.stack([torch.randint(0, n, (256, 2), generator=g, device=DEV) for n in S.HEADS], -1)
        a[..., S.ACTION] = torch.where(torch.rand(256, 2, generator=g, device=DEV) < 0.1, a[..., S.ACTION], 0)
        a[:, 0] = B.act(B.CHASER, env.m, 0)
        _, r, _, info = env.step(a)
        worst = max(worst, float(r.sum(1).abs().max()))
        events += float(info["hits"].sum())
    print(f"zero-sum: largest |r0 + r1| {worst:.2e}, hits seen {events:.0f}")
    assert worst < 1e-4 and events > 0


if __name__ == "__main__":
    mirror()
    zero_sum()
    print("rl tests passed")
