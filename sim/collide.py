"""Collision between the player's vertical cylinder and the built pieces.

Mirrors Godot's GodotSpace3D::test_body_motion (GodotPhysics3D, the engine
this project runs on): recover from overlaps, cast the motion with the same
8-step bisection, then read the contacts ("rest info") at the first unsafe
point. All shapes are exact except the contact normal, which is the
smallest-overlap separating axis of the whole piece (Godot works per mesh
triangle; on edges the two can disagree slightly).

Piece shapes, relative to the piece's cell (floor.tscn / Ramp.tscn):
  floor: box x, z in [-0.5, 0.5], y in [-0.1, 0]
  ramp:  slab rising toward its axis e: top(u) = -0.5 + u, bottom = top - 0.1,
         u (along e) and w (across) in [-0.5, 0.5]
"""

import math
from dataclasses import dataclass

import torch

from . import config as C
from .world import Near

R_HALF = math.sqrt(0.5)
BIG = 1e9


def _frame(near: Near, c: torch.Tensor):
    """Body centre relative to each piece: (d, u, w). u / w are the ramp's own
    horizontal axes (along / across the slope). c is (B, 3) or per piece (B, K, 3)."""
    d = (c[:, None, :] if c.dim() == 2 else c) - near.cell
    ex, ez = near.axis[..., 0], near.axis[..., 1]
    u = d[..., 0] * ex + d[..., 2] * ez
    w = -d[..., 0] * ez + d[..., 2] * ex
    return d, u, w


def overlap(near: Near, c: torch.Tensor, r: float, hh: float) -> torch.Tensor:
    """(B, K) exact: does the cylinder (centre c) overlap each piece?"""
    d, u, w = _frame(near, c)
    y0 = d[..., 1] - hh
    y1 = d[..., 1] + hh
    hx = (d[..., 0].abs() - 0.5).clamp(min=0)
    hz = (d[..., 2].abs() - 0.5).clamp(min=0)
    floor_hit = (y1 > -C.FLOOR_THICKNESS) & (y0 < 0.0) & (hx * hx + hz * hz < r * r)
    # The ramp's slice inside the cylinder's height band spans u_lo..u_hi.
    u_lo = (y0 + 0.5).clamp(min=-0.5)
    u_hi = (y1 + 0.5 + C.FLOOR_THICKNESS).clamp(max=0.5)
    du = (u - u_hi).clamp(min=0) + (u_lo - u).clamp(min=0)
    dw = (w.abs() - 0.5).clamp(min=0)
    ramp_hit = (u_lo < u_hi) & (du * du + dw * dw < r * r)
    none = torch.zeros_like(floor_hit)
    return torch.where(near.kind == C.FLOOR, floor_hit, torch.where(near.kind == C.RAMP, ramp_hit, none))


def _rect_push(a: torch.Tensor, b: torch.Tensor, r: float):
    """Horizontal separation of a disc (centre a, b, radius r) from the square
    [-0.5, 0.5]^2: (overlap, unit push direction (da, db))."""
    va = a - a.clamp(-0.5, 0.5)
    vb = b - b.clamp(-0.5, 0.5)
    dist = torch.sqrt(va * va + vb * vb)
    outside = dist > 1e-9
    inv = 1.0 / dist.clamp(min=1e-9)
    # Inside the square: push out through the nearest side.
    cands = torch.stack([0.5 - a, 0.5 + a, 0.5 - b, 0.5 + b], -1) + r
    in_pen, side = cands.min(-1)
    in_da = torch.where(side == 0, 1.0, torch.where(side == 1, -1.0, 0.0))
    in_db = torch.where(side == 2, 1.0, torch.where(side == 3, -1.0, 0.0))
    pen = torch.where(outside, r - dist, in_pen)
    return pen, torch.where(outside, va * inv, in_da), torch.where(outside, vb * inv, in_db)


def contact(near: Near, c: torch.Tensor, r: float, hh: float):
    """Smallest-overlap contact of the cylinder with each piece.

    Returns depth (B, K), positive only where they overlap (else -1), and the
    unit normal (B, K, 3) that pushes the body out of the piece."""
    d, u, w = _frame(near, c)
    ex, ez = near.axis[..., 0], near.axis[..., 1]
    is_ramp = near.kind == C.RAMP
    zero = torch.zeros_like(u)
    one = torch.ones_like(u)
    # Horizontal: floors in (x, z), ramps in (u, w).
    h_pen, da, db = _rect_push(torch.where(is_ramp, u, d[..., 0]), torch.where(is_ramp, w, d[..., 2]), r)
    hx = torch.where(is_ramp, da * ex - db * ez, da)
    hz = torch.where(is_ramp, da * ez + db * ex, db)
    bottom = torch.where(is_ramp, -1.0 - C.FLOOR_THICKNESS, -C.FLOOR_THICKNESS) * one
    up_pen = hh - d[..., 1]
    down_pen = d[..., 1] + hh - bottom
    # Ramp slope faces, normal n_t = (-e + up) / sqrt(2).
    s = (d[..., 1] - u) * R_HALF
    ext = (r + hh) * R_HALF
    top_value = -0.5 * R_HALF
    top_pen = top_value - (s - ext)
    under_pen = (s + ext) - (top_value - C.FLOOR_THICKNESS * R_HALF)
    big = torch.full_like(u, BIG)
    pens = torch.stack(
        [h_pen, up_pen, down_pen, torch.where(is_ramp, top_pen, big), torch.where(is_ramp, under_pen, big)], -1
    )
    nx = torch.stack([hx, zero, zero, -ex * R_HALF, ex * R_HALF], -1)
    ny = torch.stack([zero, one, -one, one * R_HALF, -one * R_HALF], -1)
    nz = torch.stack([hz, zero, zero, -ez * R_HALF, ez * R_HALF], -1)
    depth, idx = pens.min(-1)
    pick = idx[..., None]
    normal = torch.stack([nx.gather(-1, pick), ny.gather(-1, pick), nz.gather(-1, pick)], -1).squeeze(-2)
    depth = torch.where(overlap(near, c, r, hh), depth, torch.full_like(depth, -1.0))
    return depth, normal


@dataclass
class Motion:
    """GodotSpace3D::test_body_motion's MotionResult, batched."""

    collided: torch.Tensor  # (B,) bool
    travel: torch.Tensor  # (B, 3)
    remainder: torch.Tensor  # (B, 3)
    safe: torch.Tensor  # (B,)
    unsafe: torch.Tensor  # (B,)
    depth: torch.Tensor  # (B, K) contact depth, -1 where none, deepest first
    normal: torch.Tensor  # (B, K, 3)


def test_motion(near: Near, center: torch.Tensor, motion: torch.Tensor, margin: float = C.SAFE_MARGIN) -> Motion:
    """Batched test_body_motion for the cylinder whose centre is `center`."""
    r, hh = C.RADIUS, C.HALF_HEIGHT
    rm, hm = r + margin, hh + margin
    min_depth = margin * C.TEST_MOTION_MIN_CONTACT_DEPTH_FACTOR
    B = center.shape[0]
    recover = torch.zeros_like(center)
    recovered = torch.zeros(B, dtype=torch.bool, device=center.device)
    going = torch.ones_like(recovered)
    # Step 1: free the body if stuck.
    for _ in range(C.RECOVER_ATTEMPTS):
        depth, normal = contact(near, center + recover, rm, hm)
        touching = (depth > 0).any(1) & going
        recovered |= touching
        step = torch.zeros_like(center)
        for k in range(depth.shape[1]):
            n = normal[:, k]
            dk = depth[:, k] - (n * step).sum(-1)
            push = (depth[:, k] > 0) & (dk > min_depth + C.CMP_EPSILON)
            step = step + torch.where(push[:, None], n * ((dk - min_depth) * C.RECOVER_FACTOR)[:, None], 0.0)
        going = touching & (step != 0).any(-1)
        recover = recover + torch.where(going[:, None], step, 0.0)
        if not bool(going.any()):
            break
    start = center + recover
    # Step 2: how far the motion goes before touching anything (no margin).
    safe, unsafe = _cast(near, start, motion, r, hh)
    # Step 3: contacts at the first unsafe point (with margin).
    allowed = torch.clamp(motion.norm(dim=-1), max=min_depth)
    depth, normal = contact(near, start + motion * unsafe[:, None], rm, hm)
    depth = torch.where(depth >= allowed[:, None], depth, torch.full_like(depth, -1.0))
    order = torch.argsort(depth, dim=1, descending=True)
    depth = depth.gather(1, order)
    normal = normal.gather(1, order[..., None].expand(-1, -1, 3))
    collided = (recovered | (safe < 1.0)) & (depth[:, 0] > 0)
    travel = torch.where(collided[:, None], motion * safe[:, None], motion) + recover
    remainder = torch.where(collided[:, None], motion - motion * safe[:, None], torch.zeros_like(motion))
    one = torch.ones_like(safe)
    return Motion(collided, travel, remainder, torch.where(collided, safe, one), torch.where(collided, unsafe, one), depth, normal)


def _lin(v0: torch.Tensor, mv: torch.Tensor, lo, hi):
    """Times t where lo < v0 + mv t < hi (an open interval, maybe empty)."""
    lo = torch.as_tensor(lo, dtype=v0.dtype, device=v0.device).expand_as(v0)
    hi = torch.as_tensor(hi, dtype=v0.dtype, device=v0.device).expand_as(v0)
    still = mv.abs() < 1e-12
    safe_mv = torch.where(still, torch.ones_like(mv), mv)
    t1 = (lo - v0) / safe_mv
    t2 = (hi - v0) / safe_mv
    a = torch.minimum(t1, t2)
    b = torch.maximum(t1, t2)
    inside = (v0 > lo) & (v0 < hi)
    a = torch.where(still, torch.where(inside, -BIG, BIG), a)
    b = torch.where(still, torch.where(inside, BIG, -BIG), b)
    return a, b


def _disc(p0, pm, q0, qm, r: float):
    """Times t where (p0 + pm t)^2 + (q0 + qm t)^2 < r^2."""
    a = pm * pm + qm * qm
    b = 2 * (p0 * pm + q0 * qm)
    c = p0 * p0 + q0 * q0 - r * r
    disc = b * b - 4 * a * c
    flat = a < 1e-12
    sq = torch.sqrt(disc.clamp(min=0))
    a2 = torch.where(flat, torch.ones_like(a), 2 * a)
    t1 = (-b - sq) / a2
    t2 = (-b + sq) / a2
    t1 = torch.where(flat, torch.where(c < 0, -BIG, BIG), torch.where(disc > 0, t1, BIG))
    t2 = torch.where(flat, torch.where(c < 0, BIG, -BIG), torch.where(disc > 0, t2, -BIG))
    return t1, t2


def _and(*ivs):
    a = ivs[0][0]
    b = ivs[0][1]
    for x, y in ivs[1:]:
        a = torch.maximum(a, x)
        b = torch.minimum(b, y)
    return a, b


def _hull(ivs):
    """Smallest interval holding every non-empty interval (their union is convex)."""
    a = torch.full_like(ivs[0][0], BIG)
    b = torch.full_like(ivs[0][0], -BIG)
    for x, y in ivs:
        ok = x < y
        a = torch.where(ok, torch.minimum(a, x), a)
        b = torch.where(ok, torch.maximum(b, y), b)
    return a, b


def overlap_times(near: Near, start: torch.Tensor, motion: torch.Tensor, r: float, hh: float):
    """When (fractions of the motion, any real t) the moving cylinder overlaps
    each piece: an open interval (B, K) per piece, empty when start >= end.

    The overlap region is convex (piece + cylinder), so this is exact: the
    height band, then the piece's slice in that band, a rectangle in the
    piece's (u, w) frame, rounded by the radius (two strips + four corners)."""
    d, u0, w0 = _frame(near, start)
    m = motion[:, None, :].expand_as(d)
    ex, ez = near.axis[..., 0], near.axis[..., 1]
    is_ramp = near.kind == C.RAMP
    mu = torch.where(is_ramp, m[..., 0] * ex + m[..., 2] * ez, m[..., 0])
    mw = torch.where(is_ramp, -m[..., 0] * ez + m[..., 2] * ex, m[..., 2])
    u0 = torch.where(is_ramp, u0, d[..., 0])
    w0 = torch.where(is_ramp, w0, d[..., 2])
    y0, my = d[..., 1], m[..., 1]
    th = C.FLOOR_THICKNESS
    # Height band where the piece has a slice: floor -0.1-hh < y < hh,
    # ramp -1.1-hh < y < hh.
    low_y = torch.where(is_ramp, -1.0 - th - hh, -th - hh)
    band = _lin(y0, my, low_y, hh)
    # Slice edges in u: floors -0.5..0.5; ramps max(-0.5, y - hh + 0.5) ..
    # min(0.5, y + hh + 0.6). As lines in t: L(t) = l0 + my t, H(t) = h0 + my t.
    l0 = torch.where(is_ramp, y0 - hh + 0.5, torch.full_like(y0, -10.0))
    h0 = torch.where(is_ramp, y0 + hh + 0.5 + th, torch.full_like(y0, 10.0))
    mr = torch.where(is_ramp, my, torch.zeros_like(my))
    pieces = []
    # Strip across w: |w| < 0.5 and lo - r < u < hi + r.
    pieces.append(_and(_lin(w0, mw, -0.5, 0.5), _lin(u0, mu, -0.5 - r, 0.5 + r), _lin(u0 - l0, mu - mr, -r, BIG), _lin(u0 - h0, mu - mr, -BIG, r)))
    # Strip along u: lo < u < hi and |w| < 0.5 + r.
    pieces.append(_and(_lin(w0, mw, -0.5 - r, 0.5 + r), _lin(u0, mu, -0.5, 0.5), _lin(u0 - l0, mu - mr, 0.0, BIG), _lin(u0 - h0, mu - mr, -BIG, 0.0)))
    for wc in (-0.5, 0.5):
        # Corners at u = lo: -0.5 while L <= -0.5, else L(t).
        pieces.append(_and(_disc(u0 + 0.5, mu, w0 - wc, mw, r), _lin(l0, mr, -BIG, -0.5)))
        pieces.append(_and(_disc(u0 - l0, mu - mr, w0 - wc, mw, r), _lin(l0, mr, -0.5, BIG)))
        # Corners at u = hi: 0.5 while H >= 0.5, else H(t).
        pieces.append(_and(_disc(u0 - 0.5, mu, w0 - wc, mw, r), _lin(h0, mr, 0.5, BIG)))
        pieces.append(_and(_disc(u0 - h0, mu - mr, w0 - wc, mw, r), _lin(h0, mr, -BIG, 0.5)))
    # The union is convex only inside the band, so clip each piece first.
    a, b = _hull([_and(band, p) for p in pieces])
    empty = (near.kind == C.EMPTY) | (a >= b)
    return torch.where(empty, BIG, a), torch.where(empty, -BIG, b)


def _cast(near: Near, start: torch.Tensor, motion: torch.Tensor, r: float, hh: float):
    """Godot's per-shape bisection: (safe, unsafe) fractions of the motion,
    with the exact swept test (does the motion up to `frac` touch the piece)."""
    B, K = near.kind.shape
    t_in, t_out = overlap_times(near, start, motion, r, hh)
    touches = (t_in < 1.0) & (t_out > 0.0)  # anywhere along the whole motion
    at_start = touches & (t_in < 0.0)
    stuck = at_start.any(1)
    low = torch.zeros(B, K, device=start.device)
    hi = torch.ones(B, K, device=start.device)
    coeff = torch.full((B, K), 0.5, device=start.device)
    for k in range(C.CAST_STEPS):
        frac = low + (hi - low) * coeff
        col = t_in < frac
        first = k == 0
        coeff = torch.where(
            col,
            torch.where((low > 0) | first, 0.5, 0.25),
            torch.where((hi < 1.0) | first, 0.5, 0.75),
        )
        hi = torch.where(col, frac, hi)
        low = torch.where(col, low, frac)
    cast = touches & ~at_start
    low = torch.where(cast, low, torch.ones_like(low))
    hi = torch.where(cast, hi, torch.ones_like(hi))
    best_safe, j = low.min(1)
    best_unsafe = hi.gather(1, j[:, None]).squeeze(1)
    zero = torch.zeros_like(best_safe)
    return torch.where(stuck, zero, best_safe), torch.where(stuck, zero, best_unsafe)