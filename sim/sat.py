"""Godot's box-vs-cylinder separating-axis test (GodotPhysics3D, 4.6), batched.

A port of _collision_box_cylinder + SeparatorAxisTest::test_axis with margin:
the box is shape A (no margin), the player's cylinder is shape B (margin), as
in GodotCollisionSolver3D::solve_static after it swaps them. It returns the
smallest overlap over Godot's own list of axes (in Godot's order, first wins a
tie) and that axis, which is what the contact normal and depth come from.

Both building pieces are boxes: a floor is axis aligned, a ramp is a slab
tilted 45 degrees (see Ramp.tscn). The cylinder is always upright.
"""

import math

import torch

_BIG = 1e15


def _dot(a, b):
    return (a * b).sum(-1)


def _norm(v):
    n = v.norm(dim=-1, keepdim=True)
    zero = n < 1e-12
    v = torch.where(zero, torch.zeros_like(v), v / n.clamp(min=1e-30))
    return v


def box_cylinder(box_c, box_ax, half, cyl_c, r: float, hh: float, margin: float):
    """box_c (..., 3) box centre; box_ax: 3 unit axes, each (..., 3); half: 3
    half extents, each (...); cyl_c (..., 3) cylinder centre.

    Returns (hit (...), depth (...), axis (..., 3)). axis is Godot's best_axis
    ("kept as A axis"): it points from the cylinder towards the box, so the
    body is pushed out along -axis.

    All of Godot's axes are tested at once; the first smallest overlap wins,
    as with its sequential strict "<"."""
    y = torch.zeros_like(cyl_c)
    y[..., 1] = 1.0
    axes, skips = [], []
    no = torch.zeros(cyl_c.shape[:-1], dtype=torch.bool, device=cyl_c.device)
    # Faces of A, then the cylinder's caps.
    for i in range(3):
        axes.append(_norm(box_ax[i]))
        skips.append(no)
    axes.append(y)
    skips.append(no)
    # Edges of A x cylinder axis (Godot skips a near-zero cross product).
    for i in range(3):
        a = torch.linalg.cross(box_ax[i], y)
        axes.append(_norm(a))
        skips.append(_dot(a, a) < 1e-5)
    # Vertices of A, cylinder lateral surface. Godot projects the vertex's world
    # position (not relative to the cylinder) onto the horizontal plane.
    verts = []
    for i in (0, 1):
        for j in (0, 1):
            for k in (0, 1):
                p = box_c
                for n, s in enumerate((i, j, k)):
                    p = p + box_ax[n] * (half[n] * (2 * s - 1))[..., None]
                verts.append(p)
    for p in verts:
        axes.append(_norm(p - y * p[..., 1:2]))
        skips.append(no)
    # Edges of A, cylinder cap rims (skipped when perpendicular to the axis).
    starts = (0, 2, 4, 6, 0, 1, 4, 5, 0, 1, 2, 3)
    ends = (1, 3, 5, 7, 2, 3, 6, 7, 4, 5, 6, 7)
    for cap in (hh, -hh):
        cap_pos = cyl_c + y * cap
        for e in range(12):
            a, b = verts[starts[e]], verts[ends[e]]
            d = _norm(b - a)
            ed = d[..., 1]
            skip = ed.abs() < 1e-5
            diff = (cap_pos - a)[..., 1]
            inter = a + d * (diff / torch.where(skip, torch.ones_like(ed), ed))[..., None]
            tangent = torch.linalg.cross(cap_pos - inter, y)
            axes.append(_norm(torch.linalg.cross(tangent, d)))
            skips.append(skip)
    axis = torch.stack(axes, -2)  # (..., N, 3)
    skip = torch.stack(skips, -1)  # (..., N)
    # SeparatorAxisTest::test_axis (a zero axis becomes "up").
    zero = axis.abs().sum(-1, keepdim=True) < 1e-12
    axis = torch.where(zero, y[..., None, :].expand_as(axis), axis)
    length_a = sum(_dot(axis, box_ax[i][..., None, :]).abs() * half[i][..., None] for i in range(3))
    dist_a = _dot(axis, box_c[..., None, :])
    min_a, max_a = dist_a - length_a, dist_a + length_a
    ad = axis[..., 1]
    length_b = (ad * hh).abs() + r * torch.sqrt((1.0 - ad * ad).clamp(min=0.0))
    dist_b = _dot(axis, cyl_c[..., None, :])
    min_b = dist_b - length_b - margin
    max_b = dist_b + length_b + margin
    min_b = min_b - (max_a - min_a) * 0.5
    max_b = max_b + (max_a - min_a) * 0.5
    min_b = min_b - (min_a + max_a) * 0.5
    max_b = max_b - (min_a + max_a) * 0.5
    separated = ((min_b > 0.0) | (max_b < 0.0)) & ~skip
    min_b = min_b.abs()
    use_max = max_b < min_b
    depth = torch.where(use_max, max_b, min_b)
    depth = torch.where(skip, torch.full_like(depth, _BIG), depth)
    best_depth, best = depth.min(-1)
    pick = best[..., None, None].expand(*best.shape, 1, 3)
    chosen = axis.gather(-2, pick).squeeze(-2)
    flip = use_max.gather(-1, best[..., None]).squeeze(-1)
    best_axis = torch.where(flip[..., None], chosen, -chosen)
    hit = ~separated.any(-1)
    return hit, best_depth, best_axis


R2 = 1.0 / math.sqrt(2.0)
RAMP_HALF = (math.sqrt(2.0) / 2.0, 0.05 * math.sqrt(2.0) / 2.0, 0.5)  # Ramp.tscn's BoxShape3D size / 2
FLOOR_HALF = (0.5, 0.05, 0.5)


def piece_boxes(near):
    """Each near piece as a box: centre (B, K, 3), axes [3 x (B, K, 3)], and
    the half extents for floors and ramps."""
    ex, ez = near.axis[..., 0], near.axis[..., 1]
    zero = torch.zeros_like(ex)
    one = torch.ones_like(ex)
    is_ramp = (near.kind == 2)[..., None]
    # Ramp: x down the slope, y the slope's normal, z across. e is the high end.
    rx = torch.stack([-ex * R2, -one * R2, -ez * R2], -1)
    ry = torch.stack([-ex * R2, one * R2, -ez * R2], -1)
    rz = torch.stack([-ez, zero, ex], -1)
    fx = torch.stack([one, zero, zero], -1)
    fy = torch.stack([zero, one, zero], -1)
    fz = torch.stack([zero, zero, one], -1)
    axes = [torch.where(is_ramp, rx, fx), torch.where(is_ramp, ry, fy), torch.where(is_ramp, rz, fz)]
    off_ramp = torch.stack([ex * 0.025, -0.525 * one, ez * 0.025], -1)
    off_floor = torch.stack([zero, -0.05 * one, zero], -1)
    centre = near.cell + torch.where(is_ramp, off_ramp, off_floor)
    half = [torch.where(is_ramp[..., 0], RAMP_HALF[i], FLOOR_HALF[i]) for i in range(3)]
    return centre, axes, half
