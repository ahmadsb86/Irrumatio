"""Ray casts against pieces and players, batched.

Used by the build ray (BuildController's RayCast3D), the break ray and the
bat's hit rays (MeleeHitArea). Pieces are solid slabs (floor.tscn /
Ramp.tscn); a ray that starts inside a piece hits its far side (Godot's
hit_back_faces, on by default). Players are the vertical cylinder; their rays use
hit_from_inside, so a ray starting inside one hits at distance 0.
"""

import math

import torch

from . import config as C

R_HALF = math.sqrt(0.5)
INF = float("inf")


def piece_hit(cell: torch.Tensor, kind: torch.Tensor, axis: torch.Tensor, origin: torch.Tensor, direction: torch.Tensor) -> torch.Tensor:
    """Distance along each ray to each piece, INF on a miss.

    cell (..., P, 3), kind (..., P), axis (..., P, 2); origin / direction
    (..., 3) broadcast over P. direction need not be unit (t is in its units)."""
    o = origin[..., None, :] - cell
    d = direction[..., None, :].expand_as(o)
    ex, ez = axis[..., 0], axis[..., 1]
    is_ramp = kind == C.RAMP
    # Planes as (normal . p <= offset); floors: a box, ramps: a slanted slab.
    # Horizontal sides: in the ramp's own (u, w) frame, which is (x, z) for floors.
    ux = torch.where(is_ramp, ex, torch.ones_like(ex))
    uz = torch.where(is_ramp, ez, torch.zeros_like(ez))
    wx = torch.where(is_ramp, -ez, torch.zeros_like(ez))
    wz = torch.where(is_ramp, ex, torch.ones_like(ex))
    zero = torch.zeros_like(ex)
    one = torch.ones_like(ex)
    # Top / bottom: floors y <= 0, -y <= 0.1; ramps n_t . p <= -0.5 R_HALF etc.
    top_n = torch.stack([torch.where(is_ramp, -ex * R_HALF, zero), torch.where(is_ramp, one * R_HALF, one), torch.where(is_ramp, -ez * R_HALF, zero)], -1)
    top_off = torch.where(is_ramp, -0.5 * R_HALF * one, zero)
    bot_off = torch.where(is_ramp, (0.5 + C.FLOOR_THICKNESS) * R_HALF * one, C.FLOOR_THICKNESS * one)
    normals = torch.stack(
        [
            torch.stack([ux, zero, uz], -1),
            torch.stack([-ux, zero, -uz], -1),
            torch.stack([wx, zero, wz], -1),
            torch.stack([-wx, zero, -wz], -1),
            top_n,
            -top_n,
        ],
        -2,
    )  # (..., P, 6, 3)
    offsets = torch.stack([one * 0.5, one * 0.5, one * 0.5, one * 0.5, top_off, bot_off], -1)
    no = (normals * o[..., None, :]).sum(-1) - offsets  # > 0: outside this plane
    nd = (normals * d[..., None, :]).sum(-1)
    t = -no / torch.where(nd.abs() < 1e-12, torch.full_like(nd, 1e-12), nd)
    entering = nd < 0
    t_enter = torch.where(entering, t, torch.full_like(t, -INF)).amax(-1)
    t_exit = torch.where(~entering & (nd.abs() >= 1e-12), t, torch.full_like(t, INF)).amin(-1)
    parallel_out = ((nd.abs() < 1e-12) & (no > 0)).any(-1)
    starts_inside = (no <= 0).all(-1)
    hit = (t_enter <= t_exit) & (t_enter >= 0) & ~parallel_out & ~starts_inside & (kind != C.EMPTY)
    t = torch.where(hit, t_enter, torch.full_like(t_enter, INF))
    from_inside = starts_inside & (kind != C.EMPTY) & (t_exit < INF)
    return torch.where(from_inside, t_exit, t)


def cylinder_hit(center: torch.Tensor, origin: torch.Tensor, direction: torch.Tensor) -> torch.Tensor:
    """Distance along each ray (unit direction) to a player's cylinder, 0 when
    the ray starts inside (hit_from_inside), INF on a miss. Shapes broadcast."""
    r, hh = C.RADIUS, C.HALF_HEIGHT
    o = origin - center
    d = direction
    inside = (o[..., 0] ** 2 + o[..., 2] ** 2 <= r * r) & (o[..., 1].abs() <= hh)
    # Side wall.
    a = d[..., 0] ** 2 + d[..., 2] ** 2
    b = 2 * (o[..., 0] * d[..., 0] + o[..., 2] * d[..., 2])
    c = o[..., 0] ** 2 + o[..., 2] ** 2 - r * r
    disc = b * b - 4 * a * c
    sq = torch.sqrt(disc.clamp(min=0))
    t_side = (-b - sq) / (2 * a).clamp(min=1e-12)
    y_side = o[..., 1] + d[..., 1] * t_side
    side_ok = (disc >= 0) & (a > 1e-12) & (t_side >= 0) & (y_side.abs() <= hh)
    best = torch.where(side_ok, t_side, torch.full_like(t_side, INF))
    # Caps.
    for cap in (hh, -hh):
        dy = d[..., 1]
        t_cap = (cap - o[..., 1]) / torch.where(dy.abs() < 1e-12, torch.full_like(dy, 1e-12), dy)
        px = o[..., 0] + d[..., 0] * t_cap
        pz = o[..., 2] + d[..., 2] * t_cap
        ok = (dy.abs() >= 1e-12) & (t_cap >= 0) & (px * px + pz * pz <= r * r)
        best = torch.where(ok, torch.minimum(best, t_cap), best)
    return torch.where(inside, torch.zeros_like(best), best)
