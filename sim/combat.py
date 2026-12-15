"""Bat swings (MeleeHitArea + player.gd's hit path) and the camera rays.

find_target casts the 11 x 7 grid of rays through the centre-screen box; a
ray stops at the first piece or player, and the opponent counts as hit when
any ray reaches it. The headless game's viewport is square (64 x 64), which
doesn't matter: the box is sized by screen height, so the ray directions
only depend on the camera's vertical FOV.
"""


import torch

from . import config as C
from .consts import const
from .body import shape_offset
from .rays import cylinder_hit, piece_hit


def camera_pos(pos: torch.Tensor, yaw: torch.Tensor) -> torch.Tensor:
    ox, oy, oz = C.CAMERA_OFFSET
    s, c = torch.sin(yaw), torch.cos(yaw)
    return pos + torch.stack([ox * c + oz * s, torch.full_like(yaw, oy), -ox * s + oz * c], -1)


def camera_basis(yaw: torch.Tensor, pitch: torch.Tensor):
    """(right, up, back) unit vectors of the camera (basis x, y, z)."""
    sy, cy = torch.sin(yaw), torch.cos(yaw)
    sp, cp = torch.sin(pitch), torch.cos(pitch)
    zero = torch.zeros_like(yaw)
    right = torch.stack([cy, zero, -sy], -1)
    up = torch.stack([sy * sp, cp, cy * sp], -1)
    back = torch.stack([sy * cp, -sp, cy * cp], -1)
    return right, up, back


def look_dir(yaw: torch.Tensor, pitch: torch.Tensor) -> torch.Tensor:
    return -camera_basis(yaw, pitch)[2]


def _grid(device: torch.device) -> torch.Tensor:
    """Screen offsets (sx, sy) of the hit rays, in screen heights from the centre."""
    cols, rows = C.HIT_RAY_GRID
    w, h = C.HIT_BOX_SIZE
    pts = []
    for row in range(rows):
        for col in range(cols):
            pts.append((-w / 2 + w * col / (cols - 1), -h / 2 + h * row / (rows - 1)))
    return const(pts, device)


def hit_rays(yaw: torch.Tensor, pitch: torch.Tensor, fov: torch.Tensor) -> torch.Tensor:
    """(M, 77, 3) unit directions of the swing's rays (Camera3D.project_ray_normal)."""
    g = _grid(yaw.device)
    tan = torch.tan(torch.deg2rad(fov) * 0.5)
    lx = 2 * g[None, :, 0] * tan[:, None]
    ly = -2 * g[None, :, 1] * tan[:, None]
    local = torch.stack([lx, ly, -torch.ones_like(lx)], -1)
    local = local / local.norm(dim=-1, keepdim=True)
    right, up, back = camera_basis(yaw, pitch)
    return local[..., 0:1] * right[:, None] + local[..., 1:2] * up[:, None] + local[..., 2:3] * back[:, None]


def swing_hits(cam: torch.Tensor, dirs: torch.Tensor, target_center: torch.Tensor, target_pos: torch.Tensor, cell, kind, axis) -> torch.Tensor:
    """(M,) does any ray reach the target's cylinder before a piece, within
    HIT_RANGE, with the body axis at that height in clear view (core_visible)?"""
    t_target = cylinder_hit(target_center[:, None, :], cam[:, None, :], dirs)  # (M, R)
    t_piece = piece_hit(cell[:, None], kind[:, None], axis[:, None], cam[:, None, :].expand_as(dirs), dirs).amin(-1)
    reached = (t_target <= C.HIT_RANGE) & (t_target < t_piece)
    touched_y = cam[:, None, 1] + dirs[..., 1] * torch.where(reached, t_target, torch.zeros_like(t_target))
    y = torch.minimum(torch.maximum(touched_y, target_pos[:, None, 1] + C.CORE_BOTTOM), target_pos[:, None, 1] + C.CORE_TOP)
    core = torch.cat([target_pos[:, None, 0:1].expand_as(y[..., None]), y[..., None], target_pos[:, None, 2:3].expand_as(y[..., None])], -1)
    return (reached & segment_clear(cam[:, None, :].expand_as(core), core, cell[:, None], kind[:, None], axis[:, None])).any(1)


def segment_clear(a: torch.Tensor, b: torch.Tensor, cell, kind, axis) -> torch.Tensor:
    """No piece between points a and b (Godot's intersect_ray from a to b, pieces only)."""
    t = piece_hit(cell, kind, axis, a, b - a).amin(-1)
    return ~(t <= 1.0)


def sight_ok(cam: torch.Tensor, target_pos: torch.Tensor, cell, kind, axis) -> torch.Tensor:
    """MeleeHitArea.server_sight_ok: the feet, middle or head of the target's
    body axis is in clear view of the camera past the builds."""
    ok = torch.zeros(cam.shape[0], dtype=torch.bool, device=cam.device)
    for share in (0.0, 0.5, 1.0):
        y = C.CORE_BOTTOM + (C.CORE_TOP - C.CORE_BOTTOM) * share
        ok = ok | segment_clear(cam, target_pos + const([0.0, y, 0.0], cam.device), cell, kind, axis)
    return ok


def first_piece(cam: torch.Tensor, direction: torch.Tensor, length: float, cell, kind, axis):
    """(hit (M,), slot index (M,), distance (M,)) of the first piece along a ray."""
    t = piece_hit(cell, kind, axis, cam, direction)
    best, idx = t.min(1)
    return best <= length, idx, best


def facing_ok(attacker_pos: torch.Tensor, attacker_yaw: torch.Tensor, target_pos: torch.Tensor) -> torch.Tensor:
    """MeleeHitArea.server_facing_ok."""
    toward = target_pos - attacker_pos
    tx, tz = toward[:, 0], toward[:, 2]
    length = torch.sqrt(tx * tx + tz * tz)
    fx, fz = -torch.sin(attacker_yaw), -torch.cos(attacker_yaw)
    cos = (fx * tx + fz * tz) / length.clamp(min=1e-30)
    angle = torch.acos(cos.clamp(-1.0, 1.0))
    return (length < C.SERVER_POINT_BLANK) | (angle <= C.SERVER_MAX_HIT_ANGLE)


def knockback_for(attacker_pos: torch.Tensor, attacker_yaw: torch.Tensor, target_pos: torch.Tensor) -> torch.Tensor:
    """MeleeHitArea.knockback_for: away from the attacker, lifted a bit."""
    away = target_pos - attacker_pos
    away = torch.stack([away[:, 0], torch.zeros_like(away[:, 0]), away[:, 2]], -1)
    short = away.norm(dim=-1) < 0.01
    fwd = torch.stack([-torch.sin(attacker_yaw), torch.zeros_like(attacker_yaw), -torch.cos(attacker_yaw)], -1)
    away = torch.where(short[:, None], fwd, away)
    away = away / away.norm(dim=-1, keepdim=True).clamp(min=1e-30)
    v = away + const([0.0, C.KNOCKBACK_LIFT, 0.0], away.device)
    return v / v.norm(dim=-1, keepdim=True) * C.KNOCKBACK_STRENGTH


def knockback_multiplier(health: torch.Tensor) -> torch.Tensor:
    lost = 1.0 - (health / C.MAX_HEALTH).clamp(0.0, 1.0)
    return 1.0 + (C.KNOCKBACK_MAX_MULTIPLIER - 1.0) * lost


SLAM_HEIGHTS = (-0.3, -0.076, 0.15)


def slams(target_pos: torch.Tensor, push: torch.Tensor, cell, kind, axis) -> torch.Tensor:
    """The slam rule: is a piece in the way of the knockback, within the
    distance the push carries the player while it overrides control? The game
    copies it exactly (player/slam_rule.gd); change both together."""
    h = torch.stack([push[:, 0], torch.zeros_like(push[:, 0]), push[:, 2]], -1)
    speed = h.norm(dim=-1)
    direction = h / speed[:, None].clamp(min=1e-30)
    reach = speed * C.KNOCKBACK_TIME + C.RADIUS
    hit = torch.zeros_like(speed, dtype=torch.bool)
    for dy in SLAM_HEIGHTS:
        o = target_pos + const([0.0, dy, 0.0], target_pos.device)
        t = piece_hit(cell, kind, axis, o, direction).amin(1)
        hit = hit | (t <= reach)
    return hit & (speed > 0)


def target_center(pos: torch.Tensor, yaw: torch.Tensor) -> torch.Tensor:
    return pos + shape_offset(yaw)


