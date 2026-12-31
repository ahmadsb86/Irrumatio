"""Round trips: the same inputs through the compiled simulator and the real
game, compared tick by tick.

    python -m sim.roundtrip                       # some of every kind
    python -m sim.roundtrip --kinds fight walls --clips 20 --seed 5
    python -m sim.roundtrip --replay 7 --kinds fight   # clip 7 of that list again, with details

The clips come from sim/scenarios.py (a real match, one kind per part of the
game) and random_clip here (the old line). A clip passes when, on every tick, the
continuous state is within TOLERANCES and everything else is exactly equal: health,
flags, mints, purses, items, pieces with their builders, clouds and teleports.
"""

import argparse
import collections
import math
import time
from pathlib import Path

import numpy as np

from . import config as C
from . import scenarios
from .native import NativeMatch
from .replay_io import FIELDS, MATCH_FIELDS, Clip, run_clips

POS_TOL = 0.001  # a millimetre
SETTLE = 2  # ticks at a clip's start without presses
TOLERANCES = {
    "x": POS_TOL, "y": POS_TOL, "z": POS_TOL, "vx": 0.005, "vy": 0.005, "vz": 0.005,
    "yaw": 1e-4, "pitch": 1e-4, "fov": 0.005,
    "bat_x": 0.005, "bat_y": 0.005, "bat_z": 0.005, "smoke_x": 0.005, "smoke_y": 0.005, "smoke_z": 0.005,
    "impulse_x": 0.005, "impulse_y": 0.005, "impulse_z": 0.005,
}
OTHERS = 1e-6  # timers and everything counted
MATCH_LIMITS = np.array([POS_TOL if f[:5] in ("flag0", "flag1") and f[-1] in "xyz" else OTHERS for f in MATCH_FIELDS])
LIMITS = np.array([TOLERANCES.get(f, OTHERS) for f in FIELDS])


def random_clip(rng: np.random.Generator, ticks: int, both: bool) -> Clip:
    bits = np.zeros((ticks, 2), dtype=np.int64)
    dyaw = np.zeros((ticks, 2))
    dpitch = np.zeros((ticks, 2))
    starts = [None, None]
    pieces = []
    layout = rng.integers(0, 3)
    x_max = 6.0
    if layout >= 1:
        # A little structure near the host's end: ramps up, raised floors.
        x0 = int(rng.integers(2, 6))
        x_max = x0 - 0.8  # never start inside the structure
        pieces.append((x0, 0, 0, "ramp:1,0,0"))
        pieces.append((x0 + 1, 0, 0, "floor"))
        if layout == 2:
            pieces.append((x0 + 2, 1, 0, "ramp:1,0,0"))
            pieces.append((x0 + 1, 0, 1, "floor"))
            pieces.append((x0 + 3, 1, 0, "floor"))
    if rng.random() < 0.6:
        x = float(rng.uniform(0.5, x_max))
        starts[0] = {"pos": (x, -0.62, float(rng.uniform(-0.2, 0.2))), "yaw": float(rng.uniform(-math.pi, math.pi)), "pitch": float(rng.uniform(-0.6, 0.3))}
        if both:
            starts[1] = {"pos": (min(x + float(rng.uniform(0.6, 1.6)), x_max), -0.62, float(rng.uniform(-0.3, 0.3))), "yaw": math.pi / 2, "pitch": 0.0}
    players = (0, 1) if both else (0,)
    for p in players:
        t = 0
        while t < ticks:
            n = int(rng.integers(5, 50))
            keys = 0
            if rng.random() < 0.7:
                keys |= 1
            elif rng.random() < 0.3:
                keys |= 2
            if rng.random() < 0.3:
                keys |= 4 if rng.random() < 0.5 else 8
            if rng.random() < 0.15:
                keys |= 16
            turn = float(rng.normal(0, 0.02)) if rng.random() < 0.5 else 0.0
            tilt = float(rng.normal(0, 0.01)) if rng.random() < 0.3 else 0.0
            bits[t : t + n, p] = keys
            dyaw[t : t + n, p] = turn
            dpitch[t : t + n, p] = tilt
            press = rng.random()
            if press < 0.12:
                bits[t, p] |= 64  # floor
            elif press < 0.2:
                bits[t, p] |= 128  # ramp
            elif press < 0.4:
                bits[t, p] |= 32  # light swing, or start charging a grenade
                if rng.random() < 0.7:
                    bits[min(t + int(rng.integers(1, 120)), ticks - 1), p] |= 2048  # let go: throw
            elif press < 0.55:
                bits[t, p] |= 1024  # heavy swing, or drop a smoke
            elif press < 0.6:
                bits[t, p] |= 16384  # F: charge a bat throw
                bits[min(t + int(rng.integers(0, 120)), ticks - 1), p] |= 32768  # F let go: throw
            if rng.random() < 0.15:
                bits[t, p] |= (256, 512, 4096, 8192)[int(rng.integers(0, 4))]
            t += n
    # A clip's start teleports the players, and Godot's ray queries only see a
    # moved body after the next physics step: no presses until then.
    bits[:SETTLE] &= 31
    return Clip(bits=bits, dyaw=dyaw, dpitch=dpitch, starts=starts, pieces=pieces)


def record(kinds: list, seed: int, line: int, seconds: float, only=None):
    """The clips and what the sim did in each: (clips, runs)."""
    runs = [collections.defaultdict(list) for _ in kinds]
    totals = collections.Counter()

    def watch(m, i, t):
        r = runs[i]
        r["ticks"].append(m.rows()[0])
        r["match"].append(m.match_rows()[0])
        version = (int(m.w_version[0]), m.arrays()["w_damaged"][0].sum())
        if r["version"] != version:
            r["version"] = version
            r["last"] = pieces_of(m)
        r["pieces"].append(r["last"])
        r["clouds"].append(clouds_of(m))
        r["teleports"].append(teleports_of(m))
        r["counts"] = {k: int(m.arrays()[k][0].sum()) for k in ("hits", "deaths", "falls", "builds", "breaks", "points")}

    clips = scenarios.play(kinds, seed, watch, only)
    for i in range(line if only is None or only >= len(kinds) else 0):
        clip = random_clip(np.random.default_rng([seed, 1000 + i]), int(seconds * C.TICKS_PER_SECOND), True)
        clips.append(clip)
        runs.append(collections.defaultdict(list))
        m = NativeMatch(1, slots=1024, threads=1, line=True)
        m.set_bhop(False)
        m.apply_start(0, clip.starts, clip.pieces)
        for t in range(clip.ticks):
            m.step(clip.bits[t : t + 1], clip.dyaw[t : t + 1], clip.dpitch[t : t + 1])
            watch(m, len(clips) - 1, t)
            m.run_timers()
    for r in filter(None, runs):
        totals.update(r["counts"])
        totals.update(happened(r))
    print("in the clips: " + ", ".join(f"{k} {v}" for k, v in totals.items()))
    return clips, runs


def happened(run) -> dict:
    """How often each thing happened, to see that the clips cover it."""
    s, g = np.stack(run["ticks"]), np.stack(run["match"])
    col = {f: s[..., i] for i, f in enumerate(FIELDS)}
    per = {f: g[..., i] for i, f in enumerate(MATCH_FIELDS)}
    up = lambda v: int((np.diff(v, axis=0) > 0).sum())  # noqa: E731
    down = lambda v: int((np.diff(v, axis=0) < 0).sum())  # noqa: E731
    flags = [np.stack([per[f"flag0_{k}"], per[f"flag1_{k}"]], 1) for k in ("state", "left")]
    clocks = np.stack([per[f"clock{i}"] for i in range(4)], 1)
    owners = np.stack([per[f"mint{i}"] for i in range(4)], 1)
    step = np.abs(np.diff(s[..., [FIELDS.index("x"), FIELDS.index("z")]], axis=0)).max(-1)
    hop = (step > 0.4) & (np.abs(np.diff(col["y"], axis=0)) < 1.5) & (col["on_floor"][1:] > 0) & (col["on_floor"][:-1] > 0)
    stock = sum(col[f"stock_{k}"] for k in ("cross", "ortho", "zone"))
    began = np.diff(col["capture_time"], axis=0)
    ids = lambda cells: {c[:4]: c[4] for c in cells}  # noqa: E731
    handed = [(ids(a), ids(b)) for a, b in zip(run["teleports"], run["teleports"][1:]) if a != b]
    captured = sum(a[k] != b[k] for a, b in handed for k in a.keys() & b.keys())
    pending = sum(col[f"buy_{k}"] for k in ("bat", "slide", "impulse", "smoke", "cross", "ortho", "zone"))
    return {
        "swings": down(col["can_attack"]), "kept swings": up(col["swing_kept"]), "stuns": up(col["stun_left"]),
        "heavy stuns": up(col["heavy_stunned"]), "bats thrown": up(col["bat_fly"]), "smokes thrown": up(col["smoke_fly"]),
        "impulses": up(col["impulse_fly"]), "impulse flights": up(col["momentum"]),
        "clouds": sum(len(b) > len(a) for a, b in zip(run["clouds"], run["clouds"][1:])),
        "clouds gone": sum(len(b) < len(a) for a, b in zip(run["clouds"], run["clouds"][1:])),
        "wall runs": up(col["wall_on"]), "wall jumps": up(col["wall_push"]), "slides": up(col["slide_on"]),
        "hops": up(col["bhop_count"]), "ramps built": up(col["last_build"]), "item switches": int((np.diff(col["item"], axis=0) != 0).sum()),
        "bought": up(pending), "teleports out": up(stock), "placed": sum(len(b) > len(a) for a, b in zip(run["teleports"], run["teleports"][1:])),
        "picked up": sum(len(b) < len(a) for a, b in zip(run["teleports"], run["teleports"][1:])), "teleported": int(hop.sum()),
        "captures begun": int(((col["capture_time"][:-1] == 0) & (began > 0)).sum()), "captured": captured,
        "flags taken": int((np.diff(flags[0], axis=0) * (flags[0][1:] == 1) != 0).sum()), "dropped": up(flags[1]),
        "wins": up(per["win_left"]), "mints taken": int(((np.diff(owners, axis=0) != 0) & (owners[1:] >= 0)).sum()),
        "mints lost": int(((np.diff(owners, axis=0) != 0) & (owners[1:] < 0)).sum()),
        "mint pay": int(((clocks[:-1] > 4.98) & (clocks[1:] < 0.02) & (owners[1:] == owners[:-1])).sum()),
        "protected": up(col["protect"]),
    }


def pieces_of(m: NativeMatch) -> frozenset:
    a = m.arrays()
    out = set()
    for j in np.nonzero(a["w_kind"][0])[0]:
        kind = "floor"
        if a["w_kind"][0, j] == C.RAMP:
            dx, dz = C.AXES[a["w_rdir"][0, j]]
            kind = f"ramp:{dx},0,{dz}"
        out.add((*(int(v) for v in a["w_cell"][0, j]), kind, int(a["w_owner"][0, j]), int(a["w_damaged"][0, j])))
    return frozenset(out)


def clouds_of(m: NativeMatch) -> tuple:
    a = m.arrays()
    return tuple(sorted(tuple(int(v) for v in a["cloud_base"][0, k]) for k in np.nonzero(a["cloud_on"][0])[0]))


def teleports_of(m: NativeMatch) -> tuple:
    a = m.arrays()
    placed = [i for i in range(C.TP_MAX) if a["tp_state"][0, i] == 2]
    placed.sort(key=lambda i: a["tp_id"][0, i])
    cells = a["tp_cell"][0].reshape(C.TP_MAX, 3)
    return tuple((*(int(v) for v in cells[i]), int(a["tp_kind"][0, i]), int(a["tp_owner"][0, i])) for i in placed)


def from_log(log: list, ticks: int, make, empty) -> list:
    """The game's log of changes as one entry per tick."""
    changes = {e["tick"]: make(tuple(c) for c in e["cells"]) for e in log}
    out = []
    for t in range(ticks):
        empty = changes.get(t, empty)
        out.append(empty)
    return out


def differences(run, game) -> tuple:
    """(ticks compared, [(tick, what)] of the first tick that differs, largest gaps)."""
    g = game["ticks"]
    T = g.shape[0]
    s = np.stack(run["ticks"][:T])
    gap = np.abs(s - g)
    yaw = FIELDS.index("yaw")
    gap[..., yaw] = np.abs((s[..., yaw] - g[..., yaw] + math.pi) % (2 * math.pi) - math.pi)
    sm, gm = np.stack(run["match"][:T]), game["match"]
    if not run["with_match"]:  # the old line has no mints
        mints = [i for i, f in enumerate(MATCH_FIELDS) if f.startswith(("mint", "clock"))]
        gm[:, mints] = sm[:, mints]
    mgap = np.abs(sm - gm)
    found = collections.defaultdict(list)
    for t, p, f in np.argwhere(gap > LIMITS)[:400]:
        found[int(t)].append(f"p{p + 1} {FIELDS[f]}: sim {s[t, p, f]:.5g} game {g[t, p, f]:.5g}")
    for t, f in np.argwhere(mgap > MATCH_LIMITS)[:400]:
        found[int(t)].append(f"{MATCH_FIELDS[f]}: sim {sm[t, f]:.5g} game {gm[t, f]:.5g}")
    for name, make, empty in (("pieces", frozenset, frozenset()), ("teleports", tuple, ()), ("clouds", lambda c: tuple(sorted(c)), ())):
        theirs = from_log(game[name], T, make, empty)
        for t in range(T):
            if run[name][t] != theirs[t]:
                a, b = set(run[name][t]), set(theirs[t])
                found[t].append(f"{name}: sim only {sorted(a - b)[:4]}, game only {sorted(b - a)[:4]}")
                break
    if not found:
        return T, None, [], gap.max((0, 1))
    first = min(found)
    return T, first, found[first], gap[:first].max((0, 1)) if first else np.zeros(len(FIELDS))


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--kinds", nargs="*", default=[*scenarios.KINDS, "line"], help="which kinds of clip")
    ap.add_argument("--clips", type=int, default=6, help="of each kind")
    ap.add_argument("--seconds", type=float, default=6.0, help="of a clip on the old line")
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--parallel", type=int, default=8)
    ap.add_argument("--replay", type=int, default=None, help="only this clip (its number in the list), with details")
    ap.add_argument("--work", default=str(Path(__file__).resolve().parent / "runs" / "roundtrip"))
    args = ap.parse_args()
    kinds = [k for k in args.kinds if k != "line" for _ in range(args.clips)]
    start = time.time()
    clips, runs = record(kinds, args.seed, args.clips if "line" in args.kinds else 0, args.seconds, args.replay)
    if args.replay is not None:
        clips, runs = [clips[args.replay]], [runs[args.replay]]
    middle = time.time()
    games = run_clips(clips, Path(args.work), args.parallel)
    print(f"sim {middle - start:.0f} s, game {time.time() - middle:.0f} s")
    score = collections.defaultdict(lambda: [0, 0, 0])
    worst = np.zeros(len(FIELDS))
    for i, (clip, run, game) in enumerate(zip(clips, runs, games)):
        row = score[clip.name]
        row[1] += 1
        if game is None:
            print(f"clip {i} {clip.name}: the game run failed (see {args.work}/log_{i:04d}.txt)")
            continue
        run["with_match"] = clip.match
        ticks, first, what, gaps = differences(run, game)
        row[0] += first is None
        row[2] += ticks if first is None else first
        worst = np.maximum(worst, gaps)
        if first is not None:
            print(f"clip {i} {clip.name} differs at tick {first} of {ticks}: " + "; ".join(what[: 12 if args.replay is not None else 4]))
    print("largest gaps while matching: " + ", ".join(f"{f} {v:.2g}" for f, v in zip(FIELDS, worst) if v > 0))
    for name, (ok, n, ticks) in score.items():
        print(f"{name:9s} {ok}/{n} clips match, {ticks} ticks")
    print(f"{sum(v[0] for v in score.values())}/{sum(v[1] for v in score.values())} clips match")


if __name__ == "__main__":
    main()
