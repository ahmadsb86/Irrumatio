"""Godot's CharacterBody3D.move_and_slide (grounded mode), batched.

A line-by-line port of CharacterBody3D::_move_and_slide_grounded,
_set_collision_direction, _snap_on_floor / apply_floor_snap and
_on_floor_if_snapped (Godot 4.6 source), with the player's settings:
floor_stop_on_slope, floor_constant_speed, no floor_block_on_wall,
slide_on_ceiling, 15 degree wall_min_slide_angle, 0.1 floor snap, and only
static pieces to touch (no moving platforms). Branches become masks: every
body runs every slide iteration, and `live` says whose result counts.
"""

from dataclasses import dataclass

import torch

from . import config as C
from .consts import any_true, const
from .collide import Motion, test_motion
from .world import Near

UP = (0.0, 1.0, 0.0)


@dataclass
class Bodies:
    pos: torch.Tensor  # (B, 3) body origin
    vel: torch.Tensor  # (B, 3)
    yaw: torch.Tensor  # (B,)
    on_floor: torch.Tensor  # (B,) bool, collision_state.floor
    on_wall: torch.Tensor  # (B,) bool
    on_ceiling: torch.Tensor  # (B,) bool
    floor_normal: torch.Tensor  # (B, 3)
    wall_normal: torch.Tensor  # (B, 3)


def shape_offset(yaw: torch.Tensor) -> torch.Tensor:
    """The collision shape's centre relative to the origin (it turns with yaw)."""
    ox, oy, oz = C.SHAPE_OFFSET
    s, c = torch.sin(yaw), torch.cos(yaw)
    return torch.stack([ox * c + oz * s, torch.full_like(yaw, oy), -ox * s + oz * c], -1)


def _w(mask: torch.Tensor, a: torch.Tensor, b: torch.Tensor) -> torch.Tensor:
    return torch.where(mask[:, None] if a.dim() == 2 else mask, a, b)


def _dot(a: torch.Tensor, b: torch.Tensor) -> torch.Tensor:
    return (a * b).sum(-1)


def _slide(v: torch.Tensor, n: torch.Tensor) -> torch.Tensor:
    return v - n * _dot(v, n)[:, None]


def _normalized(v: torch.Tensor) -> torch.Tensor:
    n = v.norm(dim=-1, keepdim=True)
    return torch.where(n > 0, v / n.clamp(min=1e-30), torch.zeros_like(v))


def _zero_approx(v: torch.Tensor) -> torch.Tensor:
    return (v.abs() < C.CMP_EPSILON).all(-1)


def _up_like(v: torch.Tensor) -> torch.Tensor:
    up = torch.zeros_like(v)
    up[:, 1] = 1.0
    return up


def _classify(m: Motion):
    """Each contact as floor / ceiling / wall (by its normal's angle to up)."""
    valid = m.depth > 0
    ny = m.normal[..., 1].clamp(-1.0, 1.0)
    limit = C.FLOOR_MAX_ANGLE + C.FLOOR_ANGLE_THRESHOLD
    is_floor = valid & (torch.acos(ny) <= limit)
    is_ceiling = valid & ~is_floor & (torch.acos(-ny) <= limit)
    is_wall = valid & ~is_floor & ~is_ceiling
    return is_floor, is_ceiling, is_wall


def _deepest(mask: torch.Tensor, m: Motion):
    """(any, normal of the deepest contact in mask)."""
    d = torch.where(mask, m.depth, torch.full_like(m.depth, -2.0))
    i = d.argmax(1)
    n = m.normal.gather(1, i[:, None, None].expand(-1, 1, 3)).squeeze(1)
    return mask.any(1), n


def set_collision_direction(b: Bodies, m: Motion, live: torch.Tensor, apply_floor=True, apply_wall=True, apply_ceiling=True):
    """_set_collision_direction: returns this result's (floor, wall, ceiling)
    and, where `live` and the apply flags allow, updates the body's state."""
    is_floor, is_ceiling, is_wall = _classify(m)
    r_floor, floor_n = _deepest(is_floor, m)
    r_ceiling, _ = _deepest(is_ceiling, m)
    r_wall, wall_n = _deepest(is_wall, m)
    # Several different wall normals that add up to a floor count as floor.
    combined = _normalized((m.normal * is_wall[..., None]).sum(1))
    count = is_wall.sum(1)
    up_angle = torch.acos(combined[:, 1].clamp(-1.0, 1.0))
    as_floor = r_wall & ~r_floor & (count > 1) & (up_angle <= C.FLOOR_MAX_ANGLE + C.FLOOR_ANGLE_THRESHOLD)
    if apply_floor:
        set_f = live & (r_floor | as_floor)
        b.on_floor = b.on_floor | set_f
        b.floor_normal = _w(set_f, torch.where(as_floor[:, None], combined, floor_n), b.floor_normal)
    if apply_ceiling:
        b.on_ceiling = b.on_ceiling | (live & r_ceiling & ~as_floor)
    if apply_wall:
        set_w = live & r_wall & ~as_floor
        b.on_wall = b.on_wall | set_w
        b.wall_normal = _w(set_w, wall_n, b.wall_normal)
    return r_floor | as_floor, r_wall & ~as_floor, r_ceiling


def move_and_collide(b: Bodies, near: Near, motion: torch.Tensor, live: torch.Tensor, cancel_sliding: torch.Tensor, test_only=False) -> Motion:
    """PhysicsBody3D::move_and_collide: test the motion, maybe cancel the
    sideways part of recovery, then move (unless test_only)."""
    center = b.pos + shape_offset(b.yaw)
    m = test_motion(near, center, motion, yaw=b.yaw)
    motion_len = motion.norm(dim=-1)
    precision = 0.001 + motion_len * (m.unsafe - m.safe)
    keep_cancel = cancel_sliding & ~(m.collided & (m.depth[:, 0] > C.SAFE_MARGIN + precision))
    motion_n = torch.where((motion_len > C.CMP_EPSILON)[:, None], motion / motion_len.clamp(min=1e-30)[:, None], torch.zeros_like(motion))
    projected = _dot(m.travel, motion_n)
    recovery = m.travel - motion_n * projected[:, None]
    adjust = keep_cancel & (recovery.norm(dim=-1) < C.SAFE_MARGIN + precision)
    m.travel = _w(adjust, motion_n * projected[:, None], m.travel)
    m.remainder = _w(adjust, motion - m.travel, m.remainder)
    if not test_only:
        b.pos = _w(live, b.pos + m.travel, b.pos)
    return m


def _snap_motion(b: Bodies) -> torch.Tensor:
    down = torch.zeros_like(b.pos)
    down[:, 1] = -max(C.FLOOR_SNAP_LENGTH, C.SAFE_MARGIN)
    return down


def on_floor_if_snapped(b: Bodies, near: Near, was_on_floor: torch.Tensor, facing_up: torch.Tensor) -> torch.Tensor:
    ok = ~b.on_floor & was_on_floor & ~facing_up
    no = torch.zeros_like(ok)
    m = move_and_collide(b, near, _snap_motion(b), no, no, test_only=True)
    floor = _classify(m)[0].any(1)
    return ok & m.collided & floor


def snap_on_floor(b: Bodies, near: Near, was_on_floor: torch.Tensor, facing_up: torch.Tensor) -> None:
    """_snap_on_floor / apply_floor_snap: stick to the floor when walking off a step."""
    ok = ~b.on_floor & was_on_floor & ~facing_up
    no = torch.zeros_like(ok)
    m = move_and_collide(b, near, _snap_motion(b), no, no, test_only=True)
    live = ok & m.collided
    r_floor, _, _ = set_collision_direction(b, m, live, apply_wall=False, apply_ceiling=False)
    snap = live & r_floor
    travel = torch.where((m.travel.norm(dim=-1) > C.SAFE_MARGIN)[:, None], m.travel * _up_like(m.travel), torch.zeros_like(m.travel))
    b.pos = _w(snap, b.pos + travel, b.pos)


def move_and_slide(b: Bodies, near: Near, dt: float, active: torch.Tensor) -> None:
    """CharacterBody3D.move_and_slide for the `active` bodies."""
    was_on_floor = b.on_floor.clone()
    b.on_floor = b.on_floor & ~active
    b.on_wall = b.on_wall & ~active
    b.on_ceiling = b.on_ceiling & ~active
    up = _up_like(b.vel)
    motion = b.vel * dt
    motion_slide_up = _slide(motion, up)
    prev_floor_normal = b.floor_normal.clone()
    b.floor_normal = _w(active, torch.zeros_like(motion), b.floor_normal)
    b.wall_normal = _w(active, torch.zeros_like(motion), b.wall_normal)
    sliding = torch.zeros_like(active)  # !floor_stop_on_slope
    constant_ok = sliding.clone()
    first_slide = True
    facing_up = b.vel[:, 1] > 0
    total_travel = torch.zeros_like(motion)
    live = active.clone()
    for _ in range(C.MAX_SLIDES):
        if not any_true(live):
            break
        m = move_and_collide(b, near, motion, live, ~sliding)
        collided = m.collided & live
        r_floor, r_wall, r_ceiling = set_collision_direction(b, m, collided)
        # Standing still on a slope: stop.
        stop = collided & b.on_floor & ((_normalized(b.vel) + up).norm(dim=-1) < 0.01)
        undo = stop & (m.travel.norm(dim=-1) <= C.SAFE_MARGIN + C.CMP_EPSILON)
        b.pos = _w(undo, b.pos - m.travel, b.pos)
        b.vel = _w(stop, torch.zeros_like(b.vel), b.vel)
        done_zero = collided & ~stop & _zero_approx(m.remainder)
        cont = collided & ~stop & ~done_zero
        new_motion = motion.clone()
        new_motion = _w(stop | done_zero, torch.zeros_like(motion), new_motion)
        default_slide = cont.clone()
        # Wall: under the 15 degree slide threshold, stop moving sideways.
        wall_hit = cont & r_wall & (_dot(motion_slide_up, b.wall_normal) <= 0)
        h_normal = _normalized(_slide(b.wall_normal, up))
        angle = torch.acos((-_dot(h_normal, _normalized(motion_slide_up))).clamp(-1.0, 1.0)).abs()
        block = wall_hit & was_on_floor & (angle < C.WALL_MIN_SLIDE_ANGLE)
        new_motion = _w(block, up * motion[:, 1:2], new_motion)
        b.vel = _w(block, up * b.vel[:, 1:2], b.vel)
        default_slide = default_slide & ~block
        # Regular sliding.
        slide_now = default_slide & (sliding | ~b.on_floor)
        n0 = m.normal[:, 0]
        slide_motion = _slide(m.remainder, n0)
        keep_dir = b.on_floor & ~b.on_wall & ~_zero_approx(motion_slide_up)
        along = _normalized(torch.cross(torch.cross(up, m.remainder, dim=-1), b.floor_normal, dim=-1))
        slide_motion = torch.where(keep_dir[:, None], along * slide_motion.norm(dim=-1, keepdim=True), slide_motion)
        forward = _dot(slide_motion, b.vel) > 0
        new_motion = _w(slide_now, torch.where(forward[:, None], slide_motion, torch.zeros_like(slide_motion)), new_motion)
        ceil = slide_now & r_ceiling
        b.vel = _w(ceil & facing_up, _slide(b.vel, n0), b.vel)
        b.vel = _w(ceil & ~facing_up, up * b.vel[:, 1:2], b.vel)
        new_motion = _w(default_slide & ~slide_now, m.remainder, new_motion)
        total_travel = total_travel + torch.where(cont[:, None], m.travel, torch.zeros_like(m.travel))
        # Constant speed on floors.
        const = cont & was_on_floor & constant_ok & b.on_floor & ~_zero_approx(new_motion)
        travel_h = _slide(total_travel, up).norm(dim=-1)
        length = (motion_slide_up.norm(dim=-1) - travel_h).clamp(min=0)
        new_motion = _w(const, _normalized(new_motion) * length[:, None], new_motion)
        # Walking down a slope: no contact, but still on the floor after a snap.
        missed = live & ~m.collided
        if first_slide:
            snapped = missed & on_floor_if_snapped(b, near, was_on_floor, facing_up)
            constant_ok = torch.where(snapped, torch.zeros_like(constant_ok), constant_ok)
            b.pos = _w(snapped, b.pos - m.travel, b.pos)
            down_dir = _normalized(torch.cross(torch.cross(up, motion, dim=-1), prev_floor_normal, dim=-1))
            new_motion = _w(snapped, down_dir * motion_slide_up.norm(dim=-1, keepdim=True), new_motion)
            collided = collided | snapped
            sliding_now = sliding | snapped
        else:
            sliding_now = sliding
        motion = _w(live, new_motion, motion)
        live = live & collided & ~_zero_approx(motion)
        constant_ok = torch.where(live, ~constant_ok & ~sliding_now, constant_ok)
        sliding = torch.where(live, torch.ones_like(sliding), sliding_now)
        first_slide = False
    snap_on_floor(b, near, was_on_floor & active, facing_up)
    reset = active & b.on_floor & ~facing_up
    b.vel = _w(reset, _slide(b.vel, up), b.vel)
