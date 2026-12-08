"""PlayerMovement.physics_step, batched (player/player_movement.gd).

Walking, jumping, gravity, the knockback control window and the speed FOV.
Bunny-hop, slide and drift are left out (replays turn bunny-hop off in the
game too, see ReplayDriver).
"""

from dataclasses import dataclass

import torch

from . import config as C
from .body import Bodies, move_and_slide
from .world import Near

# Held-key bits (same as ReplayClip).
FORWARD, BACK, LEFT, RIGHT, JUMP = 1, 2, 4, 8, 16


@dataclass
class MoveState:
    respawn_left: torch.Tensor  # (B,) seconds of the respawn freeze left
    knockback_timer: torch.Tensor  # (B,)
    knocked_back: torch.Tensor  # (B,) bool
    fov: torch.Tensor  # (B,)


def _lerp(a: torch.Tensor, b: torch.Tensor, w) -> torch.Tensor:
    return a + (b - a) * w


def physics_step(b: Bodies, s: MoveState, near: Near, bits: torch.Tensor, active: torch.Tensor) -> None:
    """One physics tick of movement for the `active` bodies; `bits` (B,) holds
    the held-key bits for this tick."""
    dt = C.DT
    frozen = active & (s.respawn_left > 0)
    s.respawn_left = torch.where(frozen, s.respawn_left - dt, s.respawn_left)
    b.vel = torch.where(frozen[:, None], torch.zeros_like(b.vel), b.vel)
    go = active & ~frozen
    sin, cos = torch.sin(b.yaw), torch.cos(b.yaw)
    zero = torch.zeros_like(sin)
    forward = torch.stack([-sin, zero, -cos], -1)  # -basis.z
    right = torch.stack([cos, zero, -sin], -1)  # basis.x
    w = (bits & FORWARD) != 0
    sk = ((bits & BACK) != 0) & ~w
    a = (bits & LEFT) != 0
    d = ((bits & RIGHT) != 0) & ~a
    direction = forward * (w.float() - sk.float())[:, None] + right * (d.float() - a.float())[:, None]
    n = direction.norm(dim=-1, keepdim=True)
    move_dir = torch.where(n > 0, direction / n.clamp(min=1e-30), torch.zeros_like(direction))
    h_speed = b.vel[:, [0, 2]].norm(dim=-1)
    target = move_dir * C.SPEED
    weight = torch.where(b.on_floor, C.GROUND_WEIGHT * dt, C.AIR_WEIGHT * dt) * torch.ones_like(sin)
    kb = go & (s.knockback_timer > 0)
    s.knockback_timer = torch.where(kb, s.knockback_timer - dt, s.knockback_timer)
    weight = torch.where(kb, weight * C.KNOCKBACK_CONTROL, weight)
    vx = _lerp(b.vel[:, 0], target[:, 0], weight)
    vz = _lerp(b.vel[:, 2], target[:, 2], weight)
    vy = b.vel[:, 1]
    vy = torch.where(((bits & JUMP) != 0) & b.on_floor, torch.full_like(vy, C.JUMP_VELOCITY), vy)
    vy = torch.where(~b.on_floor, vy - C.GRAVITY * dt, vy)
    b.vel = torch.where(go[:, None], torch.stack([vx, vy, vz], -1), b.vel)
    move_and_slide(b, near, dt, go)
    land = go & s.knocked_back & (s.knockback_timer <= 0) & b.on_floor
    s.knocked_back = s.knocked_back & ~land
    speed_t = ((h_speed - C.SPEED) / (C.SLIDE_SPEED - C.SPEED)).clamp(0.0, 1.0)
    target_fov = _lerp(torch.full_like(speed_t, C.FOV_NORMAL), torch.full_like(speed_t, C.FOV_MAX), speed_t)
    new_fov = _lerp(s.fov, target_fov, C.FOV_LERP_SPEED * dt)
    s.fov = torch.where(go & ~s.knocked_back, new_fov, s.fov)


def start_knockback(s: MoveState, mask: torch.Tensor) -> None:
    s.knockback_timer = torch.where(mask, torch.full_like(s.knockback_timer, C.KNOCKBACK_TIME), s.knockback_timer)
    s.knocked_back = s.knocked_back | mask
