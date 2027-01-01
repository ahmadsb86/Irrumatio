"""How well does a bot judge when to cross, when to hold back and how to defend? python -m bot.judgement A.pt B.pt [matches]
Whole matches of A against B (each side half the time); both get the same numbers, so they can be compared."""
import sys
import numpy as np, torch
from sim import config as C
from . import net as N
from .advice import brain, fresh
from .env import BotEnv
from .train import D, OBS

LAST = C.LINE_LENGTH - 1
MID, SEC = LAST / 2, 15

@torch.no_grad()
def versus(a, b, E=256, limit=5400, seed=21, dll=None):
    e = BotEnv(E, threads=6, bank=0, seed=seed, lib_path=dll); e.style[:] = 0; who = (brain(a, e.size), brain(b, e.size)); fresh(e, limit)
    m = e.match.arrays(); rows = np.arange(E); side = rows % 2; h = [torch.zeros(1, E, N.MEMORY, device=D) for _ in who]
    res, open_, log = np.full(E, .5), np.ones(E, bool), {k: [] for k in ("x", "y", "alive", "carry", "on", "deaths", "flag", "pts")}
    for t in range(limit):
        act = np.zeros((E, 2, 6), np.int32)
        for i, s in enumerate((side, 1 - side)):
            o = {k: torch.from_numpy(e.obs[k][rows, s]).to(D) for k in OBS}
            with torch.autocast("cuda", torch.bfloat16): y, h[i] = who[i].step(o["vec"], o["near"], o["far"], h[i].float()); act[rows, s] = who[i].act(y.float(), o["mask"])[0].cpu().numpy()
        # Everything as (match, A or B), x from its own end.
        idx = np.stack([side, 1 - side], 1); g = lambda k: np.take_along_axis(m[k], idx, 1).copy()
        x = m["pos"][:, :, 0][rows[:, None], idx]; log["x"].append(np.where(idx == 1, LAST - x, x)); log["y"].append(m["pos"][:, :, 1][rows[:, None], idx].copy())
        log["alive"].append((g("respawn_left") <= 0) & (g("pending") == 0)); log["flag"].append(np.take_along_axis(m["flag_state"], 1 - idx, 1).copy()); log["deaths"].append(g("deaths") + g("falls")); log["pts"].append(g("points")); log["on"].append(open_.copy())
        e.step(act); over = open_ & (e.done > 0); first = np.select([e.done[over] == 1, e.done[over] == 2], [1., 0.], .5); res[over] = np.where(side[over] == 0, first, 1 - first); open_ &= e.done == 0
        if not open_.any(): break
    L = {k: np.stack(v) for k, v in log.items() if v}; T = len(L["x"]); out = []
    for i in (0, 1):
        q = 1 - i; x, al, on = L["x"][:, :, i], L["alive"][:, :, i], L["on"]; took = L["flag"][:, :, i] == 1; lost = L["flag"][:, :, q] == 1
        dead = np.zeros_like(x, bool); dead[1:] = (L["deaths"][1:, :, i] > L["deaths"][:-1, :, i]) & on[1:]
        cross = np.zeros_like(dead); cross[1:] = (x[1:] >= MID) & (x[:-1] < MID) & al[1:] & al[:-1] & on[1:] & ~took[1:]
        bad = n = 0
        for t, k in zip(*np.nonzero(cross)):
            w = slice(t, min(t + 6 * SEC, T)); d, f = np.nonzero(dead[w, k])[0], np.nonzero(took[w, k])[0]; n += 1; bad += len(d) > 0 and (len(f) == 0 or f[0] > d[0])
        home = al & on & ~took & (x < MID) & L["alive"][:, :, q]; back = np.zeros_like(home); back[SEC:] = x[SEC:] - x[:-SEC] < 0.7  # a second in which it did not go forward
        theft = np.zeros_like(lost); theft[1:] = lost[1:] & ~lost[:-1] & on[1:]; scored = ((np.diff(L["pts"][:, :, q], axis=0) > 0) & on[1:]).sum() + (res == (0 if i == 0 else 1)).sum()
        mins = on.sum() / SEC / 60
        out.append({"won": float((res == (1 if i == 0 else 0)).mean()), "crossings a minute": n / mins, "crossings that end in its death before the flag": bad / max(n, 1), "deaths a minute": dead.sum() / mins,
                    "waits while in its own half": float((home & back)[SEC:].sum() / max(home[SEC:].sum(), 1)), "its flag taken, a match": theft.sum() / E, "of those, stopped": 1 - scored / max(theft.sum(), 1), "high up (share of time)": float((L["y"][:, :, i][al & on] > 0.1).mean())})
    print(f"{a} (left) against {b}, {E} matches, median {np.median(L['on'].sum(0)) / SEC:.0f} s, drawn {(res == .5).mean():.2f}")
    for k in out[0]: print(f"  {k:48s}{out[0][k]:8.2f}{out[1][k]:8.2f}", flush=True)
    return out

if __name__ == "__main__": versus(sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 256)
