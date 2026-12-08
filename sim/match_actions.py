"""Phase A of a tick: one player's item keys, press and look change.

Mirrors PlayerInput.handle (as ReplayDriver feeds it), player._build_now,
BuildController.placement_for, the server's request_floor / request_ramp /
request_deletion checks, perform_attack_attempt and _server_apply_hit.
"""

import torch

from . import building
from . import combat
from . import config as C
from .world import ordered

F64 = torch.float64


def build_ray_lengths(m) -> torch.Tensor:
    """(E, 2) each player's build ray length: BUILD_REACH, cut short at the
    first piece. Taken at the start of the tick, like the RayCast3D's result."""
    out = []
    envs = torch.arange(m.E, device=m.device)
    cell, kind, rdir, _ = ordered(m.world, envs)
    axis = building.piece_dirs(kind, rdir)[..., [0, 2]]
    for p in (0, 1):
        cam = combat.camera_pos(m.pos[:, p], m.yaw[:, p])
        d = combat.look_dir(m.yaw[:, p], m.pitch[:, p])
        hit, _, dist = combat.first_piece(cam, d, C.BUILD_REACH, cell.float(), kind, axis)
        out.append(torch.where(hit, dist.clamp(max=C.BUILD_REACH), torch.full_like(dist, C.BUILD_REACH)))
    return torch.stack(out, 1)


def inputs(m, p: int, bits: torch.Tensor, dyaw: torch.Tensor, dpitch: torch.Tensor, ray_max: torch.Tensor) -> None:
    ok = m.respawn_left[:, p] <= 0.0  # PlayerInput.handle ignores input while frozen
    m.build_equipped[:, p] &= ~(ok & ((bits & 256) != 0))
    m.build_equipped[:, p] |= ok & ((bits & 512) != 0)
    floor_key = ok & ((bits & 64) != 0)
    ramp_key = ok & ((bits & 128) != 0) & ~floor_key
    attack = ok & ((bits & 32) != 0) & ~floor_key & ~ramp_key
    build_with_click = attack & m.build_equipped[:, p]
    swing = attack & ~m.build_equipped[:, p] & m.can_attack[:, p]
    build = floor_key | ramp_key | build_with_click
    kind = torch.where(floor_key, C.FLOOR, torch.where(ramp_key, C.RAMP, m.last_build[:, p]))
    m.build_equipped[:, p] |= build
    m.last_build[:, p] = torch.where(build, kind, m.last_build[:, p])
    if bool(build.any()):
        _build(m, p, build, kind, ray_max)
    if bool(swing.any()):
        _swing(m, p, swing)
    m.yaw[:, p] = torch.where(ok, m.yaw[:, p] + dyaw, m.yaw[:, p])
    m.pitch[:, p] = torch.where(ok, (m.pitch[:, p] + dpitch).clamp(-C.PITCH_LIMIT, C.PITCH_LIMIT), m.pitch[:, p])


def _facing(yaw: torch.Tensor) -> torch.Tensor:
    fwd = torch.stack([-torch.sin(yaw), torch.zeros_like(yaw), -torch.cos(yaw)], -1)
    return building.snap_axis(fwd)


def _build(m, p: int, mask: torch.Tensor, kind: torch.Tensor, ray_max: torch.Tensor) -> None:
    # placement_for: only standing on the ground, after GROUND_TIME_TO_BUILD.
    mask = mask & m.on_floor[:, p] & (m.grounded[:, p] >= C.GROUND_TIME_TO_BUILD)
    envs = torch.nonzero(mask).squeeze(1)
    if envs.numel() == 0:
        return
    pos = m.pos[envs, p]
    yaw = m.yaw[envs, p]
    k = kind[envs]
    origin = combat.camera_pos(pos, yaw)
    direction = combat.look_dir(yaw, m.pitch[envs, p])
    facing = _facing(yaw)
    cell, pkind, rdir, _ = ordered(m.world, envs)
    found, target, _ = building.find_placement(k, origin, direction, ray_max[envs], facing, cell, pkind, rdir)
    # BuildController: never a ramp whose centre is behind the player's feet.
    behind = ((target - pos) * facing).sum(-1) < 0
    behind = behind & (k == C.RAMP)
    found = found & ~behind
    # Server (request_floor / request_ramp).
    cellpos = target.round()
    in_reach = (pos - cellpos).norm(dim=-1) <= C.SERVER_REACH + C.BUILD_REACH_SLACK
    line = (cellpos[:, 1] == C.LINE_Y) & (cellpos[:, 2] == 0) & (cellpos[:, 0] >= 0) & (cellpos[:, 0] < C.LINE_LENGTH)
    quota_ok = line | (m.world.quota[envs, p] > 0)
    dir_for_rules = torch.where((k == C.RAMP)[:, None], facing, torch.zeros_like(facing))
    allowed = building.is_allowed(k, cellpos, dir_for_rules, cell, pkind, rdir)
    ok = found & in_reach & quota_ok & allowed
    rdir_idx = _axis_index(facing)
    full = torch.zeros(m.E, dtype=torch.bool, device=m.device)
    full[envs] = ok
    cells = torch.zeros(m.E, 3, dtype=torch.long, device=m.device)
    cells[envs] = cellpos.long()
    kinds = torch.zeros(m.E, dtype=torch.long, device=m.device)
    kinds[envs] = k
    dirs = torch.zeros(m.E, dtype=torch.long, device=m.device)
    dirs[envs] = torch.where(k == C.RAMP, rdir_idx, 0)
    m.world.add(full, cells, kinds, dirs, torch.full((m.E,), p + 1, dtype=torch.long, device=m.device))


def _axis_index(facing: torch.Tensor) -> torch.Tensor:
    x, z = facing[:, 0], facing[:, 2]
    return torch.where(x > 0.5, 0, torch.where(x < -0.5, 1, torch.where(z > 0.5, 2, 3)))


def _swing(m, p: int, mask: torch.Tensor) -> None:
    q = 1 - p
    m.can_attack[:, p] &= ~mask
    m.cooldown[:, p] = torch.where(mask, torch.tensor(C.ATTACK_COOLDOWN, dtype=F64, device=m.device), m.cooldown[:, p])
    envs = torch.nonzero(mask).squeeze(1)
    pos, yaw, pitch = m.pos[envs, p], m.yaw[envs, p], m.pitch[envs, p]
    cam = combat.camera_pos(pos, yaw)
    cell, kind, rdir, slot = ordered(m.world, envs)
    axis = building.piece_dirs(kind, rdir)[..., [0, 2]]
    cellf = cell.float()
    dirs = combat.hit_rays(yaw, pitch, m.fov[envs, p])
    t_pos, t_yaw = m.pos[envs, q], m.yaw[envs, q]
    targeted = combat.swing_hits(cam, dirs, combat.target_center(t_pos, t_yaw), cellf, kind, axis)
    # Server: reach + facing, and no hits on a player waiting to respawn.
    in_reach = (pos - t_pos).norm(dim=-1) <= C.SERVER_REACH
    lands = targeted & in_reach & combat.facing_ok(pos, yaw, t_pos) & ~m.pending[envs, q]
    if bool(lands.any()):
        push = combat.knockback_for(pos, yaw, t_pos)
        push = push * combat.knockback_multiplier(m.health[envs, q])[:, None]
        slam = combat.slams(t_pos, push, cellf, kind, axis)
        full = torch.zeros(m.E, dtype=torch.bool, device=m.device)
        full[envs] = lands
        add = torch.zeros(m.E, 3, device=m.device)
        add[envs] = torch.where(lands[:, None], push, torch.zeros_like(push))
        m.vel[:, q] += add
        m.kb_timer[:, q] = torch.where(full, C.KNOCKBACK_TIME, m.kb_timer[:, q])
        m.knocked_back[:, q] |= full
        dmg = torch.zeros(m.E, device=m.device)
        dmg[envs] = C.HIT_DAMAGE + torch.where(slam, C.SLAM_DAMAGE, 0.0)
        slam_full = torch.zeros_like(full)
        slam_full[envs] = slam & lands
        m.hits[:, p] += full.long()
        m.slams[:, p] += slam_full.long()
        m.take_damage(full, q, dmg)
    # No player in the box: the swing breaks the piece at the crosshair.
    breaking = ~targeted
    hit, idx, _ = combat.first_piece(cam, combat.look_dir(yaw, pitch), C.BREAK_RANGE, cellf, kind, axis)
    breaking = breaking & hit
    c = cellf.gather(1, idx[:, None, None].expand(-1, 1, 3)).squeeze(1)
    spawn = (c[:, 1] == C.LINE_Y) & (c[:, 2] == 0) & ((c[:, 0] == 0) | (c[:, 0] == C.LINE_LENGTH - 1))
    near = (pos - c).norm(dim=-1) <= C.SERVER_REACH + C.BUILD_REACH_SLACK
    breaking = breaking & ~spawn & near
    full = torch.zeros(m.E, dtype=torch.bool, device=m.device)
    full[envs] = breaking
    cells = torch.zeros(m.E, 3, dtype=torch.long, device=m.device)
    cells[envs] = c.long()
    m.world.remove(full, cells, torch.full((m.E,), p + 1, dtype=torch.long, device=m.device))
