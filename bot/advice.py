"""Is the turn-based bot's judgement worth anything in the real game? python -m bot.advice
1: while the in-game bot plays itself, who does each adviser say captures next, and who did.
2: the turn-based bot plays the real game itself, its moves turned into keys."""
import sys, time
import numpy as np, torch
from . import net as N
from .env import BotEnv
from .teacher import Teacher
from .train import D, OBS
from .check import NAMES
from sim import config as C

LAST = C.LINE_LENGTH - 1

def brain(path, size):
    a = N.Actor(size).to(D); d = torch.load(path, map_location=D, weights_only=False)
    a.load_state_dict({k: v.float() for k, v in (d["actor"] if "actor" in d else d["now"]["ema"]).items()}); return a.eval()

def fresh(e, limit):
    for steps in (2, limit):
        e.settings(practice=0.0, delays=0.0, from_bank=0.0, match_steps=steps)
        if steps == 2: e.reset()
    for _ in range(2): e.step(np.zeros((e.E, 2, 6), np.int32))

def auc(score, won):
    o = np.argsort(score, kind="stable"); r = np.empty(len(o)); r[o] = np.arange(len(o)); n1 = won.sum(); n0 = len(won) - n1
    return (r[won].sum() - n1 * (n1 - 1) / 2) / (n1 * n0)

@torch.no_grad()
def judge(path, E=256, steps=1800):
    e = BotEnv(E, threads=6, bank=0, seed=3); t = Teacher(e); a = brain(path, e.size); e.style[:] = 0; fresh(e, 5400)
    h = torch.zeros(1, E * 2, N.MEMORY, device=D); rows = []; caps = []; ok = []; m = e.match.arrays(); hand = []; feats = []
    for k in range(steps):
        o = {n: torch.from_numpy(e.obs[n]).to(D).flatten(0, 1) for n in OBS}
        with torch.autocast("cuda", torch.bfloat16):
            y, h = a.step(o["vec"], o["near"], o["far"], h.float()); act = a.act(y.float(), o["mask"])[0]
        if k % 5 == 0:
            s = t.see(); rows.append(t.edge(t.ask(s)[1]).cpu().numpy()); ok.append(t.ok[:, 0].copy())
            p = m["pos"]; f = m["flag_state"]
            def good(i):
                x = np.abs(p[:, i, 0] - (LAST if i else 0)); z = p[:, i, 2]; q = 1 - i
                return np.where(f[:, q] == 1, .6 + .4 * (1 - np.minimum(np.hypot(x, z) / (LAST + 1), 1)), .5 * (1 - np.minimum((LAST - x) / (LAST + 1), 1)))
            hand.append(good(0) - good(1)); feats.append((f[:, 1] == 1).astype(int) - (f[:, 0] == 1))
        e.step(act.view(E, 2, 6).int().cpu().numpy()); caps.append(e.rew[:, 0, 1].copy())
    caps = np.stack(caps); nxt = np.zeros(E); then = np.zeros_like(caps); gap = np.full(E, 1e9); gaps = np.zeros_like(caps)
    for k in reversed(range(steps)):
        gap += 1; c = caps[k] != 0; nxt[c] = caps[k][c]; gap[c] = 0; then[k] = nxt; gaps[k] = gap
    v, hd, ft = np.stack(rows), np.stack(hand), np.stack(feats); w = then[::5]; g = gaps[::5] / 15; good = (np.stack(ok) > 0) & (w != 0)
    print("boards usable", round(float(np.mean(ok)), 3), "captures", int((caps != 0).sum()))
    for name, sel in (("all", good), ("nobody carries", good & (ft == 0)), ("< 5 s before", good & (g < 5)), ("5-15 s before", good & (g >= 5) & (g < 15)), ("nobody carries, 5-15 s", good & (ft == 0) & (g >= 5) & (g < 15))):
        y = w[sel] > 0; print(f"{name:24s} n {sel.sum():7d} turn-based bot {auc(v[sel], y):.3f}  old hint {auc(hd[sel], y):.3f}", flush=True)

@torch.no_grad()
def play(looks, against, each=32, limit=1800, cold=0.3):
    """The turn-based bot's moves as keys, against scripts and the in-game bot."""
    styles = list(range(1, 14)) if against == "scripts" else [0]; E = each * len(styles)
    e = BotEnv(E, threads=6, bank=0, seed=5); t = Teacher(e, looks); e.style[:] = np.repeat(styles, each); fresh(e, limit)
    a = None if against == "scripts" else brain(against, e.size); h = torch.zeros(1, E, N.MEMORY, device=D)
    res, open_ = np.full(E, .5), np.ones(E, bool); m = e.match.arrays(); rows = np.arange(E); t0 = time.time(); caps = np.zeros(2); none = did = 0; used = np.zeros(22)
    for k in range(limit):
        act, ok = t.keys(t.moves(t.see(), cold)); none += (ok[:, 0] == 0).sum(); did += E
        if a is not None:
            o = {n: torch.from_numpy(e.obs[n][:, 1]).to(D) for n in OBS}
            with torch.autocast("cuda", torch.bfloat16): y, h = a.step(o["vec"], o["near"], o["far"], h.float()); act[:, 1] = a.act(y.float(), o["mask"])[0].cpu().numpy()
        e.step(act); used += np.bincount(e.did[:, 0], minlength=22); caps += [(e.rew[open_, 0, 1] > 0).sum(), (e.rew[open_, 0, 1] < 0).sum()]
        over = open_ & (e.done > 0); res[over] = np.select([e.done[over] == 1, e.done[over] == 2], [1., 0.], .5); open_ &= e.done == 0
        if not open_.any(): break
    print(f"looks {looks} against {against}: captures {caps.tolist()} no move {none / did:.3f} {time.time() - t0:.0f} s")
    for i, s in enumerate(styles): r = res[i * each:(i + 1) * each]; print(" ", NAMES[s], "won", round((r == 1).mean(), 2), "lost", round((r == 0).mean(), 2), flush=True)

@torch.no_grad()
def hybrid(path, looks, near, E=256, limit=2700, cold=0.3, high=9.0):
    """The turn-based bot decides, but within `near` of the other player the in-game bot's hands take over; against the in-game bot."""
    e = BotEnv(E, threads=6, bank=0, seed=5); t = Teacher(e, looks); e.style[:] = 0; fresh(e, limit); a = brain(path, e.size)
    h = torch.zeros(1, E * 2, N.MEMORY, device=D); res, open_ = np.full(E, .5), np.ones(E, bool); m = e.match.arrays(); rows = np.arange(E); side = rows % 2; caps = np.zeros(2); own = 0; n = 0; T0 = time.time()
    for k in range(limit):
        o = {n_: torch.from_numpy(e.obs[n_]).to(D).flatten(0, 1) for n_ in OBS}
        with torch.autocast("cuda", torch.bfloat16): y, h = a.step(o["vec"], o["near"], o["far"], h.float()); act = a.act(y.float(), o["mask"])[0].view(E, 2, 6).int().cpu().numpy()
        S = t.see(); mv = torch.full((E * 2,), -1, dtype=torch.int32, device=D); ix = torch.from_numpy(rows * 2 + side).to(D); mv[ix] = t.moves(S[ix], cold); keys, ok = t.keys(mv); d = np.linalg.norm(m["pos"][:, 0] - m["pos"][:, 1], axis=1)
        use = (ok[rows, side] > 0) & (d > near); act[rows[use], side[use]] = keys[rows[use], side[use]]; own += (use & open_).sum(); n += open_.sum()
        e.step(act); c = e.rew[rows, side, 1][open_]; caps += [(c > 0).sum(), (c < 0).sum()]
        over = open_ & (e.done > 0); first = np.select([e.done[over] == 1, e.done[over] == 2], [1., 0.], .5); res[over] = np.where(side[over] == 0, first, 1 - first); open_ &= e.done == 0
        if not open_.any(): break
    print(f"cold {cold} looks {looks} hands within {near}: won {(res == 1).mean():.2f} lost {(res == 0).mean():.2f} open {open_.mean():.2f} captures {caps.tolist()} turn-based share {own / n:.2f} {time.time() - T0:.0f} s", flush=True)

if __name__ == "__main__":
    if sys.argv[1] == "hybrid":
        for c in sys.argv[3:]: x = c.split(":"); hybrid(sys.argv[2], int(x[0]), float(x[1]), cold=float(x[2]) if len(x) > 2 else .3)
        sys.exit()
    if sys.argv[1] == "judge": judge(sys.argv[2])
    else: play(int(sys.argv[2]), sys.argv[3])
