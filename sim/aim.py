"""AimGeometry (building/aim_geometry.gd), batched over any leading shape.

A quad is (..., 4, 3): the corners of a piece's walking surface in order.
"""

import torch

from . import config as C
from .consts import const

INF = float("inf")
EPS = 1e-6


def surface(kind: torch.Tensor, pos: torch.Tensor, direction: torch.Tensor) -> torch.Tensor:
    """Walking surface of a piece. kind (...), pos (..., 3), direction (..., 3)
    (ramps: the grid axis the high end points to)."""
    is_ramp = (kind == C.RAMP)[..., None]
    side = torch.stack([-direction[..., 2], torch.zeros_like(direction[..., 0]), direction[..., 0]], -1) * 0.5
    high = pos + direction * 0.5
    low = pos - direction * 0.5
    low = low - const([0.0, 1.0, 0.0], pos.device)
    ramp = torch.stack([low - side, low + side, high + side, high - side], -2)
    x, y, z = pos[..., 0], pos[..., 1], pos[..., 2]
    floor = torch.stack(
        [
            torch.stack([x - 0.5, y, z - 0.5], -1),
            torch.stack([x + 0.5, y, z - 0.5], -1),
            torch.stack([x + 0.5, y, z + 0.5], -1),
            torch.stack([x - 0.5, y, z + 0.5], -1),
        ],
        -2,
    )
    return torch.where(is_ramp[..., None], ramp, floor)


def _dot(a: torch.Tensor, b: torch.Tensor) -> torch.Tensor:
    return (a * b).sum(-1)


def _normal(quad: torch.Tensor) -> torch.Tensor:
    return torch.cross(quad[..., 1, :] - quad[..., 0, :], quad[..., 3, :] - quad[..., 0, :], dim=-1)


def _inside(quad: torch.Tensor, n: torch.Tensor, p: torch.Tensor) -> torch.Tensor:
    ok = torch.ones(p.shape[:-1], dtype=torch.bool, device=p.device)
    for i in range(4):
        edge = quad[..., (i + 1) % 4, :] - quad[..., i, :]
        ok = ok & (_dot(torch.cross(edge, p - quad[..., i, :], dim=-1), n) >= -EPS)
    return ok


def ray_hits_quad(quad: torch.Tensor, origin: torch.Tensor, direction: torch.Tensor, max_t) -> torch.Tensor:
    """Distance t (0..max_t, in units of `direction`) where the ray crosses the quad, or INF."""
    n = _normal(quad)
    denom = _dot(n, direction)
    t = _dot(n, quad[..., 0, :] - origin) / torch.where(denom.abs() < EPS, torch.ones_like(denom), denom)
    ok = (denom.abs() >= EPS) & (t >= 0) & (t <= max_t) & _inside(quad, n, origin + direction * t[..., None])
    return torch.where(ok, t, torch.full_like(t, INF))


def closest_point_to_segment(p: torch.Tensor, s0: torch.Tensor, s1: torch.Tensor) -> torch.Tensor:
    """Geometry3D.get_closest_point_to_segment."""
    n = s1 - s0
    l2 = _dot(n, n)
    d = _dot(n, p - s0) / torch.where(l2 < 1e-20, torch.ones_like(l2), l2)
    d = torch.where(l2 < 1e-20, torch.zeros_like(d), d.clamp(0.0, 1.0))
    return s0 + n * d[..., None]


def closest_point_on_quad(quad: torch.Tensor, p: torch.Tensor) -> torch.Tensor:
    n = _normal(quad)
    n = n / n.norm(dim=-1, keepdim=True).clamp(min=1e-30)
    on_plane = p - n * _dot(n, p - quad[..., 0, :])[..., None]
    best = quad[..., 0, :]
    for i in range(4):
        c = closest_point_to_segment(p, quad[..., i, :], quad[..., (i + 1) % 4, :])
        closer = _dot(p - c, p - c) < _dot(p - best, p - best)
        best = torch.where(closer[..., None], c, best)
    return torch.where(_inside(quad, n, on_plane)[..., None], on_plane, best)


def closest_between_segments(p1: torch.Tensor, q1: torch.Tensor, p2: torch.Tensor, q2: torch.Tensor):
    """(distance, s on the first segment 0..1) of the closest approach."""
    d1 = q1 - p1
    d2 = q2 - p2
    r = p1 - p2
    a = _dot(d1, d1)
    e = _dot(d2, d2)
    f = _dot(d2, r)
    c = _dot(d1, r)
    b = _dot(d1, d2)
    denom = a * e - b * b
    s = torch.where(denom > 1e-12, ((b * f - c * e) / torch.where(denom > 1e-12, denom, torch.ones_like(denom))).clamp(0, 1), torch.zeros_like(a))
    t = (b * s + f) / torch.where(e > 1e-12, e, torch.ones_like(e))
    t_c = t.clamp(0, 1)
    s = torch.where(t < 0, (-c / torch.where(a > 1e-12, a, torch.ones_like(a))).clamp(0, 1), s)
    s = torch.where(t > 1, ((b - c) / torch.where(a > 1e-12, a, torch.ones_like(a))).clamp(0, 1), s)
    t = torch.where(e > 1e-12, t_c, torch.zeros_like(t_c))
    c1 = p1 + d1 * s[..., None]
    c2 = p2 + d2 * t[..., None]
    dist = (c1 - c2).norm(dim=-1)
    s_proj = torch.where(a < EPS, torch.zeros_like(a), (_dot(c1 - p1, d1) / torch.where(a < EPS, torch.ones_like(a), a)).clamp(0, 1))
    return dist, s_proj


def segment_quad_distance(quad: torch.Tensor, a: torch.Tensor, b: torch.Tensor):
    """(distance, s on a..b) of the closest approach of the segment and the quad."""
    t = ray_hits_quad(quad, a, b - a, 1.0)
    best_d = (a - closest_point_on_quad(quad, a)).norm(dim=-1)
    best_s = torch.zeros_like(best_d)
    d_b = (b - closest_point_on_quad(quad, b)).norm(dim=-1)
    better = d_b < best_d
    best_d = torch.where(better, d_b, best_d)
    best_s = torch.where(better, torch.ones_like(best_s), best_s)
    for i in range(4):
        dist, s = closest_between_segments(a, b, quad[..., i, :], quad[..., (i + 1) % 4, :])
        better = dist < best_d
        best_d = torch.where(better, dist, best_d)
        best_s = torch.where(better, s, best_s)
    crossed = t != INF
    return torch.where(crossed, torch.zeros_like(best_d), best_d), torch.where(crossed, t, best_s)


def center(quad: torch.Tensor) -> torch.Tensor:
    return quad.mean(-2)


def move_toward(a: torch.Tensor, b: torch.Tensor, delta: float) -> torch.Tensor:
    """Vector3.move_toward."""
    v = b - a
    length = v.norm(dim=-1, keepdim=True)
    step = a + v / length.clamp(min=1e-30) * delta
    return torch.where((length <= delta) | (length < C.CMP_EPSILON), b, step)
