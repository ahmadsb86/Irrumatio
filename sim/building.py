"""Building: PlacementRules.find_placement (the client's aim) and the
server's checks (request_floor / request_ramp), batched over requests.

Each request carries its environment's pieces (all slots, in registry order
so ties break the same way). One known difference: on a near miss the game
scans candidates in order with a 0.02 m tie window; here the closest
distance wins and, within the tie window of it, the nearest along the ray.
"""

import torch

from . import aim
from . import config as C

INF = float("inf")


def _axes(device: torch.device) -> torch.Tensor:
    a = torch.tensor(C.AXES, dtype=torch.float32, device=device)
    return torch.stack([a[:, 0], torch.zeros(4, device=device), a[:, 1]], -1)  # (4, 3)


def piece_dirs(kind: torch.Tensor, rdir: torch.Tensor) -> torch.Tensor:
    """Ramp high-end direction (..., 3) per piece (zero for floors)."""
    d = _axes(kind.device)[rdir]
    return torch.where((kind == C.RAMP)[..., None], d, torch.zeros_like(d))


def candidates(build_kind: torch.Tensor, facing: torch.Tensor, cell: torch.Tensor, kind: torch.Tensor, rdir: torch.Tensor):
    """PlacementRules.candidates: (pos (M, P*4, 3), source piece index (M, P*4),
    valid (M, P*4)), in registry order then the rule's order."""
    M, P, _ = cell.shape
    p = cell.float()
    e = piece_dirs(kind, rdir)
    up = torch.tensor([0.0, 1.0, 0.0], device=p.device)
    axes = _axes(p.device)
    f = facing[:, None, :]
    is_floor = (kind == C.FLOOR)[..., None]
    is_ramp = (kind == C.RAMP)[..., None]
    build_floor = (build_kind == C.FLOOR)[:, None, None]
    # Floors build next to floors (4 axes) and at a ramp's two ends.
    ff = [p + axes[i] for i in range(4)]
    fr = [p + e, p - e - up, p, p]
    # Ramps build on a floor (on it / off its edge) and continue a ramp facing the same way.
    rf = [p + up, p + up + f, p, p]
    rr = [p + e + up, p - e - up, p, p]
    same_dir = (e - f).abs().sum(-1, keepdim=True) < 1e-3
    out = []
    ok = []
    for i in range(4):
        pos = torch.where(build_floor, torch.where(is_floor, ff[i], fr[i]), torch.where(is_floor, rf[i], rr[i]))
        valid_floor = is_floor | (is_ramp & (i < 2))
        valid_ramp = (is_floor & (i < 2)) | (is_ramp & same_dir & (i < 2))
        out.append(pos)
        ok.append(torch.where(build_floor, valid_floor, valid_ramp).squeeze(-1))
    pos = torch.stack(out, 2).reshape(M, P * 4, 3)
    valid = torch.stack(ok, 2).reshape(M, P * 4)
    source = torch.arange(P, device=p.device)[:, None].expand(P, 4).reshape(P * 4)[None].expand(M, -1)
    return pos, source, valid


def occupied(pos: torch.Tensor, cell: torch.Tensor, kind: torch.Tensor) -> torch.Tensor:
    """(M, N) is each position (M, N, 3) a piece's cell?"""
    same = (pos[:, :, None, :].round() == cell[:, None, :, :].float()).all(-1) & (kind != C.EMPTY)[:, None, :]
    return same.any(-1)


def _cell_box_has(kind_b: torch.Tensor, pos: torch.Tensor, point: torch.Tensor) -> torch.Tensor:
    """PlacementRules.cell_box(kind, pos).grow(EPS).has_point(point)."""
    bottom = torch.where(kind_b == C.FLOOR, pos[..., 1], pos[..., 1] - 1.0)
    e = C.PLACE_EPS
    lo = torch.stack([pos[..., 0] - 0.5, bottom, pos[..., 2] - 0.5], -1) - e
    hi = lo + 1.0 + 2 * e
    return ((point >= lo) & (point <= hi)).all(-1)


def can_see(eye: torch.Tensor, point: torch.Tensor, quad: torch.Tensor, cell: torch.Tensor, kind: torch.Tensor, rdir: torch.Tensor) -> torch.Tensor:
    """PlacementRules.can_see for N points per request: eye (M, 3), point (M, N, 3),
    quad (M, N, 4, 3); the request's pieces are the blockers."""
    target = aim.move_toward(point, aim.center(quad), C.SIGHT_INSET)
    reach = (eye[:, None, :] - target).norm(dim=-1) + 2.0  # (M, N)
    key = cell.float()  # (M, P, 3)
    near = (key - eye[:, None, :]).norm(dim=-1)  # (M, P)
    blocker = aim.surface(kind, key, piece_dirs(kind, rdir))  # (M, P, 4, 3)
    ray = target - eye[:, None, :]  # (M, N, 3)
    t = aim.ray_hits_quad(blocker[:, None], eye[:, None, None, :], ray[:, :, None, :], 1.0 - C.PLACE_EPS)  # (M, N, P)
    counts = (kind != C.EMPTY)[:, None, :] & (near[:, None, :] <= reach[..., None])
    return ~((t != INF) & counts).any(-1)


def find_placement(build_kind, origin, direction, max_t, facing, cell, kind, rdir):
    """PlacementRules.find_placement for M requests. Returns (found (M,),
    pos (M, 3), inferred (M,)). Pieces: cell (M, P, 3), kind / rdir (M, P)."""
    pos, source, valid = candidates(build_kind, facing, cell, kind, rdir)
    key = cell.float().gather(1, source[..., None].expand(-1, -1, 3))
    radius = max_t + 2.0
    valid = valid & ((key - origin[:, None, :]).norm(dim=-1) <= radius[:, None])
    valid = valid & ~occupied(pos, cell, kind)
    bk = build_kind[:, None].expand_as(valid)
    valid = valid & ~_cell_box_has(bk, pos, origin[:, None, :])
    f = facing[:, None, :].expand_as(pos)
    quad = aim.surface(bk, pos, f)  # (M, N, 4, 3)
    o = origin[:, None, :].expand_as(pos)
    d = direction[:, None, :].expand_as(pos)
    t = aim.ray_hits_quad(quad, o, d, max_t[:, None])
    hit_point = o + d * torch.where(t == INF, torch.zeros_like(t), t)[..., None]
    hit_ok = valid & (t != INF) & can_see(origin, hit_point, quad, cell, kind, rdir)
    t_hit = torch.where(hit_ok, t, torch.full_like(t, INF))
    best_hit = t_hit.argmin(1)
    any_hit = hit_ok.any(1)
    # Near miss: the surface passing closest to the ray (past NEAR_T).
    near_start = origin + direction * torch.clamp(max_t, max=C.NEAR_T)[:, None]
    end = origin + direction * max_t[:, None]
    a = near_start[:, None, :].expand_as(pos)
    b = end[:, None, :].expand_as(pos)
    dist, s = aim.segment_quad_distance(quad, a, b)
    along = C.NEAR_T + s * (max_t[:, None] - C.NEAR_T)
    seen = aim.closest_point_on_quad(quad, a + (b - a) * s[..., None])
    in_reach = (o - aim.closest_point_on_quad(quad, o)).norm(dim=-1) <= max_t[:, None]
    near_ok = valid & (max_t[:, None] > C.NEAR_T) & (dist <= C.SNAP_DISTANCE) & in_reach
    near_ok = near_ok & can_see(origin, seen, quad, cell, kind, rdir)
    dist = torch.where(near_ok, dist, torch.full_like(dist, INF))
    d_best = dist.min(1, keepdim=True).values
    tied = near_ok & (dist < d_best + C.TIE)
    best_near = torch.where(tied, along, torch.full_like(along, INF)).argmin(1)
    any_near = near_ok.any(1)
    pick = torch.where(any_hit, best_hit, best_near)
    chosen = pos.gather(1, pick[:, None, None].expand(-1, 1, 3)).squeeze(1)
    return any_hit | any_near, chosen, ~any_hit


def is_allowed(build_kind, pos, facing, cell, kind, rdir) -> torch.Tensor:
    """PlacementRules.is_allowed (server): the cell is free and one of the
    connection rules (within 3 m) offers it."""
    pos = pos.round()
    free = ~occupied(pos[:, None, :], cell, kind).squeeze(1)
    cand, source, valid = candidates(build_kind, facing, cell, kind, rdir)
    key = cell.float().gather(1, source[..., None].expand(-1, -1, 3))
    valid = valid & ((key - pos[:, None, :]).norm(dim=-1) <= 3.0)
    offered = (valid & (cand == pos[:, None, :]).all(-1)).any(1)
    return free & offered


def snap_axis(v: torch.Tensor) -> torch.Tensor:
    """PlacementRules.snap_axis: the nearest grid axis of a horizontal vector."""
    x, z = v[..., 0], v[..., 2]
    use_x = x.abs() > z.abs()
    sx = torch.where(use_x, torch.sign(x), torch.zeros_like(x))
    sz = torch.where(use_x, torch.zeros_like(z), torch.sign(z))
    return torch.stack([sx, torch.zeros_like(sx), sz], -1)
