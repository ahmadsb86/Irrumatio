"""Whole matches between a finished bot and its own older copies: python -m bot.duel --run night1

The scripts lose every match against a good bot, so they can't tell two good ones apart; these can.
"""

import argparse
import copy

import numpy as np
import torch

from bot import net as N
from bot.env import BotEnv
from bot.train import D, OBS, ROOT, USE_NAMES


@torch.no_grad()
def duel(a, b, e: BotEnv, limit: int) -> tuple[np.ndarray, np.ndarray, np.ndarray]:
    """What a got from each match (1, 0.5, 0), how many choices it took, and what a did. a plays each side in half of them."""
    e.style[:] = 0
    for steps in (2, limit):  # begins at 0 and ends together
        e.settings(practice=0.0, delays=0.0, from_bank=0.0, match_steps=steps)
        if steps == 2:
            e.reset()
    for _ in range(2):  # everyone starts anew
        e.step(np.zeros((e.E, 2, 6), np.int32))
    rows = np.arange(e.E)
    side = rows % 2
    h = [torch.zeros(1, e.E, N.MEMORY, device=D) for _ in range(2)]
    result, length, open_ = np.full(e.E, 0.5), np.full(e.E, limit), np.ones(e.E, bool)
    used = np.zeros(e.size["USES"])
    for t in range(limit):
        act = np.zeros((e.E, 2, 6), np.int32)
        for i, (who, s) in enumerate(((a, side), (b, 1 - side))):
            o = {k: torch.from_numpy(e.obs[k][rows, s]).to(D) for k in OBS}
            with torch.autocast("cuda", torch.bfloat16):
                y, h[i] = who.step(o["vec"], o["near"], o["far"], h[i].float())
                act[rows, s] = who.act(y.float(), o["mask"])[0].cpu().numpy()
        e.step(act)
        used += np.bincount(e.did[rows, side][open_], minlength=len(used))
        over = open_ & (e.done > 0)
        first = np.select([e.done[over] == 1, e.done[over] == 2], [1.0, 0.0], 0.5)
        result[over], length[over] = np.where(side[over] == 0, first, 1 - first), t + 1
        open_ &= e.done == 0
        if not open_.any():
            break
    return result, length, used


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--run", required=True)
    p.add_argument("--file", default="final.pt")
    p.add_argument("--against", nargs="*", help="files in the run's pool; every sixth and all exploiters if left out")
    p.add_argument("--matches", type=int, default=128)
    p.add_argument("--limit", type=int, default=5400, help="choices (15 a second) before a match counts as a draw")
    x = p.parse_args()
    run = ROOT / x.run
    d = torch.load(run / x.file, map_location="cpu", weights_only=False)
    a = N.Actor(d["size"]).to(D)
    a.load_state_dict(d["now"]["ema"])
    b = copy.deepcopy(a)
    names = [f.name for f in sorted((run / "pool").glob("*.pt"))]
    old = [n for n in names if n[0] == "m"]
    against = x.against or sorted({*old[::6], old[-1]}) + [n for n in names if n[0] == "x"]
    e = BotEnv(x.matches, lib_path=run / "irr_bot.dll", threads=6, bank=0, seed=11)
    print("same", end=" ")
    for name in [None, *against]:
        if name:
            b.load_state_dict(torch.load(run / "pool" / name, map_location=D))
            print(name, end=" ")
        r, n, used = duel(a, b, e, x.limit)
        print(f"won {np.mean(r == 1):.2f} drawn {np.mean(r == 0.5):.2f} lost {np.mean(r == 0):.2f} median {np.median(n) / 15:.0f} s", flush=True)
    print({k: round(float(v), 4) for k, v in zip(USE_NAMES, used / used.sum())})


if __name__ == "__main__":
    main()
