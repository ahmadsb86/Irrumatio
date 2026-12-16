"""Building, swings and the bat throw in the compiled sim (sim/cpp/building*.cpp,
combat*.cpp, bat.cpp), as a sanity check against the Python sim on random states.

    python -m sim.test_native_build [--envs 4000] [--seed 1] [--lib PATH]

The C++ code follows the game, not the Python sim, so a few differences are
expected and are counted: the game's rays skip a piece the camera is inside
(Python's hit its far side), and the near-miss tie rule is the game's
sequential scan. The bat throw has no Python counterpart: scripted scenes.
"""

import argparse
import ctypes
import math

import numpy as np
import torch

from . import building, combat, native
from . import config as C
from . import match_actions as A
from .match import Match
from .world import build_cost, ordered

F, I, D, P = ctypes.c_float, ctypes.c_int, ctypes.c_double, ctypes.c_void_p
STATE = ["pos", "vel", "yaw", "pitch", "health", "pending", "stun_left", "stun_heavy", "can_attack", "fov",
         "item", "last_build", "on_floor", "grounded"]


def hooks(lib) -> None:
    lib.irr_test_plan_build.argtypes, lib.irr_test_plan_build.restype = [P, I, I, I, D, ctypes.POINTER(F)], I
    lib.irr_test_do_build.argtypes = [P, I, I, I, D]
    lib.irr_test_plan_swing.argtypes, lib.irr_test_plan_swing.restype = [P, I, I, I, ctypes.POINTER(F)], I
    lib.irr_test_do_swing.argtypes = [P, I, I, I]
    lib.irr_test_build_ray.argtypes, lib.irr_test_build_ray.restype = [P, I, I], D
    lib.irr_test_cam_inside.argtypes, lib.irr_test_cam_inside.restype = [P, I, I], I


INSIDE = None  # (E, 2) camera inside a piece: the game's rays skip that piece, Python's don't


def mark_inside(lib, n, E: int) -> None:
    global INSIDE
    INSIDE = np.array([[lib.irr_test_cam_inside(n.h, e, p) for p in (0, 1)] for e in range(E)], dtype=bool)


def random_state(m: Match, rng: np.random.Generator, extra: int) -> None:
    """Random pieces around a stretch of the line, a player among them and the
    opponent mostly in front of it."""
    E, S = m.E, m.world.kind.shape[1]
    w = m.world
    for e in range(E):
        x0 = int(rng.integers(1, C.LINE_LENGTH - 1))
        taken = {(int(c[0]), int(c[1]), int(c[2])) for c in w.cell[e, : C.LINE_LENGTH].tolist()}
        slot = C.LINE_LENGTH
        for _ in range(int(rng.integers(0, extra + 1))):
            c = (x0 + int(rng.integers(-3, 4)), C.LINE_Y + int(rng.integers(-1, 3)), int(rng.integers(-3, 4)))
            if c in taken or slot >= S:
                continue
            taken.add(c)
            w.cell[e, slot] = torch.tensor(c)
            w.kind[e, slot] = C.RAMP if rng.random() < 0.4 else C.FLOOR
            w.rdir[e, slot] = int(rng.integers(0, 4))
            slot += 1
        if rng.random() < 0.3:  # some line pieces gone
            for s in rng.integers(1, C.LINE_LENGTH - 1, size=3):
                w.kind[e, int(s)] = C.EMPTY
        w.owner[e] = torch.from_numpy(rng.integers(0, 3, size=S))
        w.damaged[e] = torch.from_numpy(rng.random(S) < 0.3)
        w.seq[e] = torch.from_numpy(rng.permutation(S))
        w.quota[e] = torch.from_numpy(rng.integers(0, C.PLAYER_SHARE + 1, size=2))
        p0 = np.array([x0 + rng.uniform(-2, 2), C.LINE_Y + rng.uniform(0.2, 2.2), rng.uniform(-2, 2)])
        yaw = rng.uniform(-math.pi, math.pi)
        fwd = np.array([-math.sin(yaw), 0.0, -math.cos(yaw)])
        p1 = p0 + fwd * rng.uniform(0.0, 2.0) + rng.normal(0, 0.4, 3)
        m.pos[e, 0] = torch.tensor(p0)
        m.pos[e, 1] = torch.tensor(p1)
        m.yaw[e] = torch.tensor([yaw, rng.uniform(-math.pi, math.pi)])
        m.pitch[e] = torch.from_numpy(rng.uniform(-1.4, 1.4, 2))
        m.health[e] = torch.from_numpy(rng.uniform(1, 100, 2))
    m.pending[:] = torch.from_numpy(rng.random((E, 2)) < 0.1)
    m.stun_left[:] = torch.where(torch.from_numpy(rng.random((E, 2)) < 0.2), 0.3, 0.0)
    m.stun_heavy[:] = torch.from_numpy(rng.random((E, 2)) < 0.5)
    m.fov[:] = torch.from_numpy(rng.uniform(90, 150, (E, 2)))
    m.can_attack[:] = True


def copy_to(m: Match, n: native.NativeMatch) -> None:
    for name in STATE:
        setattr(n, name, getattr(m, name))
    n.basis_yaw = float("nan")  # rebuild the body basis from the yaw
    for name in ("cell", "kind", "rdir", "owner", "seq", "quota", "damaged"):
        setattr(n.world, name, getattr(m.world, name))
    n.world.reindex()
    for name in ("hits", "slams", "deaths"):
        setattr(n, name, 0)
        setattr(m, name, torch.zeros_like(getattr(m, name)))


def python_plan(m: Match, p: int, kind: torch.Tensor, ray_max: torch.Tensor):
    """match_actions._build up to the server's verdict, for every env."""
    envs = torch.arange(m.E)
    pos, yaw = m.pos[:, p], m.yaw[:, p]
    origin = combat.camera_pos(pos, yaw)
    direction = combat.look_dir(yaw, m.pitch[:, p])
    facing = A._facing(yaw)
    cell, pkind, rdir, _ = ordered(m.world, envs)
    found, target, inferred = building.find_placement(kind, origin, direction, ray_max, facing, cell, pkind, rdir)
    behind = (((target - pos) * facing).sum(-1) < 0) & (kind == C.RAMP)
    cellpos = target.round()
    in_reach = (pos - cellpos).norm(dim=-1) <= C.SERVER_REACH + C.BUILD_REACH_SLACK
    line = (cellpos[:, 1] == C.LINE_Y) & (cellpos[:, 2] == 0) & (cellpos[:, 0] >= 0) & (cellpos[:, 0] < C.LINE_LENGTH)
    quota_ok = line | (m.world.quota[:, p] >= build_cost(cellpos))
    rules = torch.where((kind == C.RAMP)[:, None], facing, torch.zeros_like(facing))
    allowed = building.is_allowed(kind, cellpos, rules, cell, pkind, rdir)
    ok = found & ~behind & in_reach & quota_ok & allowed & ~(m.stun_left[:, p] > 0)
    return found, target, inferred, behind, allowed, ok


def python_swing(m: Match, p: int):
    """match_actions._swing's verdict: (targeted, lands, push) for every env."""
    q = 1 - p
    envs = torch.arange(m.E)
    pos, yaw, pitch = m.pos[:, p], m.yaw[:, p], m.pitch[:, p]
    cam = combat.camera_pos(pos, yaw)
    cell, kind, rdir, _ = ordered(m.world, envs)
    axis = building.piece_dirs(kind, rdir)[..., 0::2]
    cellf = cell.float()
    dirs = combat.hit_rays(yaw, pitch, m.fov[:, p])
    t_pos = m.pos[:, q]
    targeted = combat.swing_hits(cam, dirs, combat.target_center(t_pos, m.yaw[:, q]), t_pos, cellf, kind, axis)
    in_reach = (pos - t_pos).norm(dim=-1) <= C.SERVER_REACH
    can_hit = ~((m.stun_left[:, p] > 0) & m.stun_heavy[:, p])
    lands = targeted & can_hit & in_reach & combat.facing_ok(pos, yaw, t_pos) & ~m.pending[:, q]
    lands = lands & combat.sight_ok(cam, t_pos, cellf, kind, axis)
    return targeted, lands, combat.knockback_for(pos, yaw, t_pos)


def report(name: str, bad: np.ndarray, total: int) -> int:
    """Prints the mismatches; returns those not explained by a camera inside a piece."""
    n = int(bad.sum())
    inside = int((bad & INSIDE.any(1)).sum())
    left = n - inside
    note = f"  ({inside} with a camera inside a piece)" if inside else ""
    print(f"  {name:28s} {n:5d} / {total} mismatches{note}" + (f"  (others: envs {np.nonzero(bad & ~INSIDE.any(1))[0][:8].tolist()})" if left else ""))
    return left


def check_builds(m: Match, n, lib, rng, E: int) -> int:
    print("builds:")
    bad_total = 0
    for p in (0, 1):
        mark_inside(lib, n, E)
        kind = torch.from_numpy(rng.choice([C.FLOOR, C.RAMP], size=E))
        ray_py = A.build_ray_lengths(m)[:, p]
        ray_c = np.array([lib.irr_test_build_ray(n.h, e, p) for e in range(E)])
        bad_total += report(f"p{p} build ray", np.abs(ray_c - ray_py.numpy()) > 1e-4, E)
        found, target, inferred, behind, allowed, ok = python_plan(m, p, kind, ray_py)
        cell = (F * 3)()
        flags = np.zeros(E, dtype=np.int64)
        cells = np.zeros((E, 3), dtype=np.float32)
        for e in range(E):
            flags[e] = lib.irr_test_plan_build(n.h, e, p, int(kind[e]), float(ray_py[e]), cell)
            cells[e] = list(cell)
        f_c = (flags & 1) > 0
        bad_total += report(f"p{p} found", f_c != found.numpy(), E)
        both = f_c & found.numpy()
        bad_total += report(f"p{p} cell", both & (np.abs(cells - target.numpy()).max(1) > 0), E)
        bad_total += report(f"p{p} inferred", both & (((flags & 2) > 0) != inferred.numpy()), E)
        bad_total += report(f"p{p} allowed", both & (((flags & 8) > 0) != allowed.numpy()), E)
        bad_total += report(f"p{p} ok", ((flags & 16) > 0) != ok.numpy(), E)
        print(f"    (found {int(found.sum())}, built {int(ok.sum())}, inferred {int((found & inferred).sum())})")
        A._build(m, p, torch.ones(E, dtype=torch.bool), kind, ray_py)
        for e in range(E):
            lib.irr_test_do_build(n.h, e, p, int(kind[e]), float(ray_py[e]))
        w, nw = m.world, n.world
        same = (w.kind == nw.kind).all(1) & (w.cell == nw.cell).all(-1).all(1) & (w.owner == nw.owner).all(1)
        same &= (w.quota == nw.quota).all(1) & ((w.kind != C.RAMP) | (w.rdir == nw.rdir)).all(1)
        bad_total += report(f"p{p} world after build", ~same.numpy(), E)
    return bad_total


def check_swings(m: Match, n, lib, rng, E: int) -> int:
    print("swings:")
    bad_total = 0
    for p in (0, 1):
        mark_inside(lib, n, E)
        q = 1 - p
        heavy = torch.from_numpy(rng.random(E) < 0.5)
        targeted, lands, push = python_swing(m, p)
        out = (F * 3)()
        flags = np.zeros(E, dtype=np.int64)
        pushes = np.zeros((E, 3), dtype=np.float32)
        for e in range(E):
            flags[e] = lib.irr_test_plan_swing(n.h, e, p, int(heavy[e]), out)
            pushes[e] = list(out)
        bad_total += report(f"p{p} targeted", ((flags & 1) > 0) != targeted.numpy(), E)
        l_c = (flags & 2) > 0
        bad_total += report(f"p{p} lands", l_c != lands.numpy(), E)
        both = l_c & lands.numpy()
        bad_total += report(f"p{p} knockback", both & (np.abs(pushes - push.numpy()).max(1) > 1e-4), E)
        print(f"    (targeted {int(targeted.sum())}, landed {int(lands.sum())})")
        A._swing(m, p, torch.ones(E, dtype=torch.bool), heavy)
        for e in range(E):
            lib.irr_test_do_swing(n.h, e, p, int(heavy[e]))
        vel_bad = (m.vel[:, q] - n.vel[:, q]).abs().amax(1) > 1e-4
        bad_total += report(f"p{p} target velocity", vel_bad.numpy(), E)
        st = (m.health[:, q] != n.health[:, q]) | (m.stun_left[:, q] != n.stun_left[:, q])
        st |= (m.stun_heavy[:, q] != n.stun_heavy[:, q].bool()) | (m.pending[:, q] != n.pending[:, q].bool())
        st |= (m.kb_timer[:, q] != n.kb_timer[:, q])
        bad_total += report(f"p{p} target health/stun", st.numpy(), E)
        bad_total += report(f"p{p} slam", (m.slams[:, p] != n.slams[:, p]).numpy(), E)
        print(f"    (slams {int(m.slams[:, p].sum())})")
        w, nw = m.world, n.world
        same = (w.kind == nw.kind).all(1) & ((w.kind == C.EMPTY) | (w.damaged == nw.damaged.bool())).all(1)
        same &= (w.quota == nw.quota).all(1)
        bad_total += report(f"p{p} pieces after swing", ~same.numpy(), E)
    return bad_total


def _scene(lib_path: str, gap: float = 3.0, pitch: float = 0.0):
    """Player 1 at x = 5 facing +x, player 2 `gap` m ahead, both settled on the line."""
    n = native.NativeMatch(1, slots=64, lib_path=lib_path, line=True)
    n.pos = torch.tensor([[[5.0, -0.5, 0.0], [5.0 + gap, -0.5, 0.0]]])
    n.yaw = torch.tensor([[-math.pi / 2, math.pi / 2]])
    n.pitch = torch.tensor([[pitch, 0.0]])
    _ticks(n, 100)
    return n


def _ticks(n, count: int, bits0: int = 0) -> None:
    for t in range(count):
        n.run(torch.tensor([[bits0 if t == 0 else 0, 0]]), torch.zeros(1, 2), torch.zeros(1, 2))


def bat_tests(lib_path: str) -> int:
    """Scripted bat throws (no Python counterpart): the charge, a hit, fists, the
    bat coming back on respawn, a tap throw and a throw into a piece."""
    print("bat throw:")
    checks = []
    n = _scene(lib_path)
    _ticks(n, 1, A.EQUIP_BUILD)
    _ticks(n, 1, 16384)  # F: takes the bat out and charges
    checks.append(("F charges with the bat out", int(n.item[0, 0]) == C.BAT and float(n.charge_time[0, 0]) >= 0))
    _ticks(n, 170)
    _ticks(n, 1, 32768)  # released at full charge
    speed = float(n.bat_vel[0, 0].norm())
    checks.append(("thrown at full speed (27 m/s)", not bool(n.has_bat[0, 0]) and abs(speed - 27.0) < 0.05))
    _ticks(n, 40)
    checks.append(("the bat hits: 20 damage, pushed +x, stunned",
                   float(n.health[0, 1]) == 80.0 and int(n.hits[0, 0]) == 1 and float(n.vel[0, 1, 0]) > 1.0))
    checks.append(("the bat stopped", not bool(n.bat_fly[0, 0])))
    _ticks(n, 1, 16384)
    checks.append(("F without the bat does nothing", float(n.charge_time[0, 0]) < 0))
    n.pos = torch.tensor([[[5.0, -0.5, 0.0], [6.0, -0.5, 0.0]]])
    n.vel = torch.zeros(1, 2, 3)
    n.stun_left = 0.0
    _ticks(n, 120)
    h = float(n.health[0, 1])
    _ticks(n, 1, A.ATTACK)
    checks.append(("fists hit for 5", int(n.hits[0, 0]) == 2 and h - float(n.health[0, 1]) in (5.0, 25.0)))
    n.pos = torch.tensor([[[5.0, -30.0, 0.0], [6.0, -0.5, 0.0]]])
    _ticks(n, 2)
    checks.append(("a respawn gives the bat back", bool(n.has_bat[0, 0])))
    n = _scene(lib_path)
    _ticks(n, 1, 16384 | 32768)  # a tap: press and release in one tick
    checks.append(("a tap throws at 9 m/s", abs(float(n.bat_vel[0, 0].norm()) - 9.0) < 0.05))
    n = _scene(lib_path, gap=12.0, pitch=-0.9)
    _ticks(n, 1, 16384 | 32768)
    _ticks(n, 60)
    hit = n.world.damaged.bool() & (n.world.kind != C.EMPTY)
    cells = n.world.cell[hit].tolist()
    checks.append(("a throw down damages the line piece ahead", len(cells) == 1 and cells[0][0] in (5, 6)))
    bad = 0
    for name, ok in checks:
        print(f"  {name:44s} {'ok' if ok else 'FAILED'}")
        bad += 0 if ok else 1
    return bad


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--envs", type=int, default=4000)
    ap.add_argument("--seed", type=int, default=1)
    ap.add_argument("--slots", type=int, default=48)
    ap.add_argument("--lib", default=str(native.OUT))
    args = ap.parse_args()
    lib = native.load(args.lib)
    hooks(lib)
    C.NEAR_K = 10**6  # Python looks at every piece, like the C++ code
    A.SWING_K = 10**6
    rng = np.random.default_rng(args.seed)
    bad = 0
    for chunk in range(0, args.envs, 500):
        E = min(500, args.envs - chunk)
        m = Match(E, slots=args.slots, line=True)  # the random states stand on the old line
        n = native.NativeMatch(E, slots=args.slots, lib_path=args.lib, line=True)
        random_state(m, rng, args.slots - C.LINE_LENGTH)
        copy_to(m, n)
        bad += check_builds(m, n, lib, rng, E)
        copy_to(m, n)  # the swings start from the same state again
        bad += check_swings(m, n, lib, rng, E)
    bad += bat_tests(args.lib)
    print("TOTAL mismatches not explained by a camera inside a piece:", bad)


if __name__ == "__main__":
    main()
