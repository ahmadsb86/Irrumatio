"""Round trips: random inputs through the simulator and the real game, then
compare the two, tick by tick.

    python -m sim.roundtrip --clips 40 --seconds 6 [--both] [--seed 1]

Each clip starts from a fresh match (optionally with extra pieces and moved
players), plays random but purposeful inputs, and must give the same state:
  - positions within POS_TOL (2 cm), and the rest of the continuous state
    within its own tolerance;
  - discrete state exactly: on floor, health, points, respawn, held item,
    swing ready, and the set of pieces with their owners.
A clip passes when no tick breaks a rule. Slams use the same rule in both
(sim/combat.py `slams`, player/slam_rule.gd); a health mismatch after a sim
slam is flagged, to point at that rule first.
"""

import argparse
import math
import time
from pathlib import Path

import numpy as np
import torch

from . import config as C
from .match import Match
from .replay_io import FIELDS, Clip, run_clips

POS_TOL = 0.02
SETTLE = 2  # ticks at a clip's start without presses
TOLERANCES = {
    "x": POS_TOL, "y": POS_TOL, "z": POS_TOL,
    "vx": 0.05, "vy": 0.05, "vz": 0.05,
    "yaw": 1e-3, "pitch": 1e-3, "fov": 0.05,
    "respawn_left": 1e-6, "knockback_timer": 1e-6, "grounded_time": 1e-6,
    "stun_left": 1e-6, "charge": 1e-6,
}
EXACT = ["on_floor", "health", "points", "respawn_pending", "build_equipped", "can_attack",
         "heavy_stunned", "item", "smoke_left", "impulse_left"]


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


def simulate(clips: list, device: str = "cpu"):
    """Runs every clip in one batched Match (one environment per clip).
    Returns rows (N, T, 2, F), piece sets per tick and slam flags (N, T, 2)."""
    n = len(clips)
    T = clips[0].ticks
    m = Match(n, device=device, line=True)  # replays start on the old line
    for i, c in enumerate(clips):
        m.apply_start(i, c.starts, c.pieces)
    bits = torch.tensor(np.stack([c.bits for c in clips], 1), device=m.device)
    dyaw = torch.tensor(np.stack([c.dyaw for c in clips], 1), dtype=torch.float32, device=m.device)
    dpitch = torch.tensor(np.stack([c.dpitch for c in clips], 1), dtype=torch.float32, device=m.device)
    rows = []
    pieces = []
    slams = []
    clouds = []
    for t in range(T):
        before = m.slams.clone()
        m.step(bits[t], dyaw[t], dpitch[t])
        rows.append(m.rows().cpu().numpy())
        pieces.append(_piece_sets(m))
        clouds.append(_cloud_sets(m))
        slams.append((m.slams != before).cpu().numpy())
        m.run_timers()
    print(f"sim events: hits {int(m.hits.sum())}, slams {int(m.slams.sum())}, deaths {int(m.deaths.sum())}, falls {int(m.falls.sum())}")
    return np.stack(rows, 1), pieces, np.stack(slams, 1), clouds


def simulate_native(clips: list):
    """simulate() on the compiled sim (sim/native.py): same outputs."""
    from .native import NativeMatch

    n = len(clips)
    T = clips[0].ticks
    m = NativeMatch(n, line=True)  # replays start on the old line
    for i, c in enumerate(clips):
        m.apply_start(i, c.starts, c.pieces)
    bits = np.stack([c.bits for c in clips], 1).astype(np.int64)
    dyaw = np.stack([c.dyaw for c in clips], 1).astype(np.float64)
    dpitch = np.stack([c.dpitch for c in clips], 1).astype(np.float64)
    rows, pieces, slams, clouds = [], [], [], []
    for t in range(T):
        before = m.slams.clone()
        m.step(bits[t], dyaw[t], dpitch[t])
        rows.append(m.rows().numpy().copy())
        pieces.append(_piece_sets(m))
        clouds.append(_cloud_sets(m))
        slams.append((m.slams != before).numpy())
        m.run_timers()
    print(f"sim events: hits {int(m.hits.sum())}, slams {int(m.slams.sum())}, deaths {int(m.deaths.sum())}, falls {int(m.falls.sum())}")
    return np.stack(rows, 1), pieces, np.stack(slams, 1), clouds


def max_gaps(rows, games, players) -> dict:
    """Largest |sim - game| per field over every clip and tick (how exact it is)."""
    out = {}
    for i, game in enumerate(games):
        if game is None:
            continue
        g = game["ticks"]
        s = rows[i][: g.shape[0]][:, list(players)]
        d = np.abs(s - g[:, list(players)]).reshape(-1, len(FIELDS)).max(0)
        for k, name in enumerate(FIELDS):
            out[name] = max(out.get(name, 0.0), float(d[k]))
    return out


def _cloud_sets(m: Match) -> list:
    """Each env's live smoke clouds, as a sorted list of landing cells (duplicates kept)."""
    base, on = m.cloud_base.cpu().numpy(), m.cloud_on.cpu().numpy()
    return [tuple(sorted(tuple(int(v) for v in base[e, k]) for k in np.nonzero(on[e])[0])) for e in range(m.E)]


def _piece_sets(m: Match) -> list:
    w = m.world
    cell, kind, rdir, owner, damaged = (x.cpu().numpy() for x in (w.cell, w.kind, w.rdir, w.owner, w.damaged))
    out = []
    for e in range(m.E):
        s = set()
        for j in np.nonzero(kind[e])[0]:
            x, y, z = (int(v) for v in cell[e, j])
            if kind[e, j] == C.FLOOR:
                t = "floor"
            else:
                dx, dz = C.AXES[rdir[e, j]]
                t = f"ramp:{dx},0,{dz}"
            s.add((x, y, z, t, int(owner[e, j]), int(damaged[e, j])))
        out.append(frozenset(s))
    return out


def _game_piece_sets(log: list, ticks: int) -> list:
    out = []
    current = frozenset()
    events = {e["tick"]: frozenset(tuple(c) for c in e["cells"]) for e in log}
    for t in range(ticks):
        current = events.get(t, current)
        out.append(current)
    return out


def _game_cloud_sets(log: list, ticks: int) -> list:
    out = []
    current = ()
    events = {e["tick"]: tuple(sorted(tuple(c) for c in e["cells"])) for e in log}
    for t in range(ticks):
        current = events.get(t, current)
        out.append(current)
    return out


def compare(sim_rows, sim_pieces, sim_slams, game, players, sim_clouds=None) -> dict:
    """First disagreement of one clip: {"ok", "tick", "what", "worst_pos"}."""
    g = game["ticks"]
    gp = _game_piece_sets(game["pieces"], g.shape[0])
    gc = _game_cloud_sets(game.get("clouds", []), g.shape[0])
    worst = 0.0
    for t in range(g.shape[0]):
        for p in players:
            s, r = sim_rows[t, p], g[t, p]
            d = np.abs(s[:3] - r[:3]).max()
            worst = max(worst, float(d))
            for name, tol in TOLERANCES.items():
                i = FIELDS.index(name)
                diff = abs(s[i] - r[i])
                if name == "yaw":
                    diff = abs((s[i] - r[i] + math.pi) % (2 * math.pi) - math.pi)
                if diff > tol:
                    edge = name == "grounded_time" and d < 0.002 and s[FIELDS.index("on_floor")] != r[FIELDS.index("on_floor")]
                    note = " (edge contact noise)" if edge else ""
                    return {"ok": False, "tick": t, "what": f"p{p + 1} {name}: sim {s[i]:.4f} game {r[i]:.4f}{note}", "worst_pos": worst, "edge": edge}
            for name in EXACT:
                i = FIELDS.index(name)
                if abs(s[i] - r[i]) > 1e-4:
                    slam = name == "health" and sim_slams[: t + 1, 1 - p].any()
                    # Godot finds contacts with GJK, whose tolerance moves the body
                    # a fraction of a mm; at a piece edge that can flip on_floor a
                    # tick early or late. The sim cannot follow that noise.
                    edge = name == "on_floor" and d < 0.002
                    what = f"p{p + 1} {name}: sim {s[i]:g} game {r[i]:g}" + (" (after a sim slam)" if slam else "") + (" (edge contact noise)" if edge else "")
                    return {"ok": False, "tick": t, "what": what, "worst_pos": worst, "slam": slam, "edge": edge}
        if sim_pieces[t] != gp[t]:
            extra = sorted(sim_pieces[t] - gp[t])
            missing = sorted(gp[t] - sim_pieces[t])
            return {"ok": False, "tick": t, "what": f"pieces: sim only {extra}, game only {missing}", "worst_pos": worst}
        if sim_clouds is not None and sim_clouds[t] != gc[t]:
            return {"ok": False, "tick": t, "what": f"clouds: sim {sim_clouds[t]} game {gc[t]}", "worst_pos": worst}
    return {"ok": True, "tick": None, "what": "", "worst_pos": worst}


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--clips", type=int, default=20)
    ap.add_argument("--seconds", type=float, default=6.0)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--both", action="store_true", help="both players act (needs the replay ownership flag)")
    ap.add_argument("--parallel", type=int, default=8)
    ap.add_argument("--device", default="cpu", help="cpu or cuda")
    ap.add_argument("--compile", action="store_true", help="fuse the hot kernels (sim/fast.py, needs Triton)")
    ap.add_argument("--moves-only", action="store_true", help="only movement keys and looking (no presses)")
    ap.add_argument("--torch", action="store_true", help="the old PyTorch sim (move_and_slide physics) instead of the compiled one")
    ap.add_argument("--work", default=str(Path(__file__).resolve().parent / "runs" / "roundtrip"))
    args = ap.parse_args()
    rng = np.random.default_rng(args.seed)
    ticks = int(args.seconds * C.TICKS_PER_SECOND)
    clips = [random_clip(rng, ticks, args.both) for _ in range(args.clips)]
    if args.moves_only:
        for c in clips:
            c.bits &= 31
    t0 = time.time()
    if args.compile:
        from . import fast

        fast.enable()
    rows, pieces, slams, clouds = simulate(clips, args.device) if args.torch else simulate_native(clips)
    t1 = time.time()
    games = run_clips(clips, Path(args.work), args.parallel)
    t2 = time.time()
    players = (0, 1) if args.both else (0,)
    passed = 0
    noise = 0
    for i, game in enumerate(games):
        if game is None:
            print(f"clip {i}: the game run failed (see {args.work}/log_{i:04d}.txt)")
            continue
        sim_pieces = [pieces[t][i] for t in range(ticks)]
        r = compare(rows[i], sim_pieces, slams[i], game, players, [clouds[t][i] for t in range(ticks)])
        passed += r["ok"]
        noise += r.get("edge", False)
        status = "ok  " if r["ok"] else "FAIL"
        detail = "" if r["ok"] else f" at tick {r['tick']}: {r['what']}"
        print(f"clip {i:3d} {status} worst position gap {r['worst_pos'] * 100:.2f} cm{detail}")
    gaps = max_gaps(rows, games, players)
    print("largest gaps: " + ", ".join(f"{k} {v:.2g}" for k, v in gaps.items() if v > 0))
    print(f"{passed}/{len(clips)} clips match, {noise} more differ only by edge contact noise. sim {t1 - t0:.1f} s, game {t2 - t1:.1f} s")


if __name__ == "__main__":
    main()
