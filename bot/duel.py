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


SEEN = ("teleporters placed", "teleported", "flags taken from home", "of them from a side tile", "credits earned")


def placed(m: dict) -> np.ndarray:
    """Teleporters each player has standing, (E, 2)."""
    out = m["tp_state"] == 2
    return np.stack([(out & (m["tp_owner"] == p + 1)).sum(1) for p in (0, 1)], 1)


@torch.no_grad()
def duel(a, b, e: BotEnv, limit: int) -> tuple[np.ndarray, np.ndarray, np.ndarray, dict]:
    """What a got from each match (1, 0.5, 0), how many choices it took, what a pressed and what came of it (SEEN). a plays each side in half of them."""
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
    m = e.match.arrays()
    seen = {k: 0 for k in SEEN}
    now = lambda: (m["tp_hops"].copy(), m["flag_state"].copy(), m["credits"].copy(), placed(m))  # noqa: E731
    before = now()
    for t in range(limit):
        act = np.zeros((e.E, 2, 6), np.int32)
        for i, (who, s) in enumerate(((a, side), (b, 1 - side))):
            o = {k: torch.from_numpy(e.obs[k][rows, s]).to(D) for k in OBS}
            with torch.autocast("cuda", torch.bfloat16):
                y, h[i] = who.step(o["vec"], o["near"], o["far"], h[i].float())
                act[rows, s] = who.act(y.float(), o["mask"])[0].cpu().numpy()
        e.step(act)
        used += np.bincount(e.did[rows, side][open_], minlength=len(used))
        # What it did with the match, but not across the start of the next one.
        on = open_ & (e.done == 0)
        r, s = rows[on], side[on]
        seen["teleported"] += int((m["tp_hops"][r, s] - before[0][r, s]).clip(0).sum())
        took = (before[1][r, 1 - s] == 0) & (m["flag_state"][r, 1 - s] == 1)
        seen["flags taken from home"] += int(took.sum())
        z = m["pos"][r, s, 2]
        seen["of them from a side tile"] += int((took & (np.abs(z) > 1)).sum())
        seen["credits earned"] += int((m["credits"][r, s] - before[2][r, s]).clip(0).sum())
        seen["teleporters placed"] += int((placed(m)[r, s] - before[3][r, s]).clip(0).sum())
        before = now()
        over = open_ & (e.done > 0)
        first = np.select([e.done[over] == 1, e.done[over] == 2], [1.0, 0.0], 0.5)
        result[over], length[over] = np.where(side[over] == 0, first, 1 - first), t + 1
        open_ &= e.done == 0
        if not open_.any():
            break
    return result, length, used, seen


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--run", required=True)
    p.add_argument("--file", default="final.pt")
    p.add_argument("--against", nargs="*", help="files in the run's pool; every sixth and all exploiters if left out")
    p.add_argument("--brain", nargs="*", default=[], help="other finished brains to play, such as bot/brains/night1.pt")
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
    for name in [None, *x.brain, *against]:
        if name in x.brain:
            b.load_state_dict({k: v.float() for k, v in torch.load(name, map_location=D, weights_only=False)["actor"].items()})
            print(name, end=" ")
        elif name:
            b.load_state_dict(torch.load(run / "pool" / name, map_location=D))
            print(name, end=" ")
        r, n, used, seen = duel(a, b, e, x.limit)
        print(f"won {np.mean(r == 1):.2f} drawn {np.mean(r == 0.5):.2f} lost {np.mean(r == 0):.2f} median {np.median(n) / 15:.0f} s; a match: "
              + ", ".join(f"{k} {v / x.matches:.2f}" for k, v in seen.items()), flush=True)
    print({k: round(float(v), 4) for k, v in zip(USE_NAMES, used / used.sum())})


if __name__ == "__main__":
    main()
