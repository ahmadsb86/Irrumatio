"""Phase A of a tick: one player's item keys, press and look change.

Mirrors PlayerInput.handle (as ReplayDriver feeds it), player._build_now,
BuildController.placement_for, the server's request_floor / request_ramp /
request_deletion checks, perform_attack_attempt and _server_apply_hit.
"""

import torch

from . import building
from . import combat
from . import config as C
from . import consts
from .consts import any_true
from .world import build_cost, nearby_ordered, ordered

F64 = torch.float64
# Pieces a swing tests: any piece a hit ray (HIT_RANGE) or the break ray
# (BREAK_RANGE) can touch has its centre within SWING_RADIUS of the camera.
SWING_K = 16
SWING_RADIUS = C.BREAK_RANGE + 1.0


def build_ray_lengths(m) -> torch.Tensor:
    """(E, 2) each player's build ray length: BUILD_REACH, cut short at the
    first piece. Taken at the start of the tick, like the RayCast3D's result."""
    out = []
    envs = torch.arange(m.E, device=m.device)
    cell, kind, rdir, _ = ordered(m.world, envs)
    axis = building.piece_dirs(kind, rdir)[..., 0::2]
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
    if any_true(build):
        _build(m, p, build, kind, ray_max)
    if any_true(swing):
        _swing(m, p, swing)
    m.yaw[:, p] = torch.where(ok, m.yaw[:, p] + dyaw, m.yaw[:, p])
    m.pitch[:, p] = torch.where(ok, (m.pitch[:, p] + dpitch).clamp(-C.PITCH_LIMIT, C.PITCH_LIMIT), m.pitch[:, p])


def _facing(yaw: torch.Tensor) -> torch.Tensor:
    fwd = torch.stack([-torch.sin(yaw), torch.zeros_like(yaw), -torch.cos(yaw)], -1)
    return building.snap_axis(fwd)


def _active(m, mask: torch.Tensor):
    """The envs to work on and their mask: only the masked ones normally, every
    env under a CUDA graph (which can't hold data-dependent shapes)."""
    envs = torch.nonzero(mask).squeeze(1) if consts.EARLY_EXIT else torch.arange(m.E, device=m.device)
    return envs, mask[envs]


def _scatter(m, envs: torch.Tensor, values: torch.Tensor) -> torch.Tensor:
    """Per-env values of the worked-on envs, spread back to all E (zeros elsewhere)."""
    out = torch.zeros((m.E, *values.shape[1:]), dtype=values.dtype, device=m.device)
    out[envs] = values
    return out


def _build(m, p: int, mask: torch.Tensor, kind: torch.Tensor, ray_max: torch.Tensor) -> None:
    # placement_for: only standing on the ground, after GROUND_TIME_TO_BUILD.
    mask = mask & m.on_floor[:, p] & (m.grounded[:, p] >= C.GROUND_TIME_TO_BUILD)
    if not any_true(mask):
        return
    envs, sub = _active(m, mask)
    pos = m.pos[envs, p]
    yaw = m.yaw[envs, p]
    k = kind[envs]
    origin = combat.camera_pos(pos, yaw)
    direction = combat.look_dir(yaw, m.pitch[envs, p])
    facing = _facing(yaw)
    cell, pkind, rdir, _, over = nearby_ordered(m.world, envs, origin, C.NEAR_K, C.NEAR_RADIUS)
    m.near_overflow[:, p] += _scatter(m, envs, (over & sub).long())
    found, target, _ = building.find_placement(k, origin, direction, ray_max[envs], facing, cell, pkind, rdir)
    # BuildController: never a ramp whose centre is behind the player's feet.
    behind = ((target - pos) * facing).sum(-1) < 0
    behind = behind & (k == C.RAMP)
    found = found & ~behind
    # Server (request_floor / request_ramp).
    cellpos = target.round()
    in_reach = (pos - cellpos).norm(dim=-1) <= C.SERVER_REACH + C.BUILD_REACH_SLACK
    line = (cellpos[:, 1] == C.LINE_Y) & (cellpos[:, 2] == 0) & (cellpos[:, 0] >= 0) & (cellpos[:, 0] < C.LINE_LENGTH)
    quota_ok = line | (m.world.quota[envs, p] >= build_cost(cellpos))
    dir_for_rules = torch.where((k == C.RAMP)[:, None], facing, torch.zeros_like(facing))
    allowed = building.is_allowed(k, cellpos, dir_for_rules, cell, pkind, rdir)
    ok = found & in_reach & quota_ok & allowed & sub
    dirs = torch.where(k == C.RAMP, _axis_index(facing), 0)
    # Rebuilding the line is free and unowned (BuildWorld.add_piece), so it can't leak the pool.
    owner = _scatter(m, envs, torch.where(line, 0, p + 1))
    m.world.add(_scatter(m, envs, ok), _scatter(m, envs, cellpos.long()), _scatter(m, envs, k), _scatter(m, envs, dirs), owner)


def _axis_index(facing: torch.Tensor) -> torch.Tensor:
    x, z = facing[:, 0], facing[:, 2]
    return torch.where(x > 0.5, 0, torch.where(x < -0.5, 1, torch.where(z > 0.5, 2, 3)))


def _swing(m, p: int, mask: torch.Tensor) -> None:
    q = 1 - p
    m.can_attack[:, p] &= ~mask
    m.cooldown[:, p] = torch.where(mask, C.ATTACK_COOLDOWN, m.cooldown[:, p])
    envs, sub = _active(m, mask)
    pos, yaw, pitch = m.pos[envs, p], m.yaw[envs, p], m.pitch[envs, p]
    cam = combat.camera_pos(pos, yaw)
    # The hit rays and the break ray only reach pieces near the camera: test those
    # (in registry order, so ties break the same way), not all of them.
    cell, kind, rdir, _, over = nearby_ordered(m.world, envs, cam, SWING_K, SWING_RADIUS)
    m.near_overflow[:, p] += _scatter(m, envs, (over & sub).long())
    axis = building.piece_dirs(kind, rdir)[..., 0::2]
    cellf = cell.float()
    dirs = combat.hit_rays(yaw, pitch, m.fov[envs, p])
    t_pos, t_yaw = m.pos[envs, q], m.yaw[envs, q]
    targeted = combat.swing_hits(cam, dirs, combat.target_center(t_pos, t_yaw), cellf, kind, axis)
    # Server: reach + facing, and no hits on a player waiting to respawn.
    in_reach = (pos - t_pos).norm(dim=-1) <= C.SERVER_REACH
    lands = targeted & in_reach & combat.facing_ok(pos, yaw, t_pos) & ~m.pending[envs, q] & sub
    if any_true(lands):
        push = combat.knockback_for(pos, yaw, t_pos)
        push = push * combat.knockback_multiplier(m.health[envs, q])[:, None]
        # A slam's path can be several metres long: it looks at every piece.
        all_cell, all_kind, all_rdir, _ = ordered(m.world, envs)
        all_axis = building.piece_dirs(all_kind, all_rdir)[..., 0::2]
        slam = combat.slams(t_pos, push, all_cell.float(), all_kind, all_axis)
        full = _scatter(m, envs, lands)
        m.vel[:, q] += _scatter(m, envs, torch.where(lands[:, None], push, torch.zeros_like(push)))
        m.kb_timer[:, q] = torch.where(full, C.KNOCKBACK_TIME, m.kb_timer[:, q])
        m.knocked_back[:, q] |= full
        dmg = _scatter(m, envs, C.HIT_DAMAGE + torch.where(slam, C.SLAM_DAMAGE, 0.0))
        m.hits[:, p] += full.long()
        m.slams[:, p] += _scatter(m, envs, slam & lands).long()
        m.take_damage(full, q, dmg)
    # No player in the box: the swing breaks the piece at the crosshair.
    breaking = ~targeted & sub
    hit, idx, _ = combat.first_piece(cam, combat.look_dir(yaw, pitch), C.BREAK_RANGE, cellf, kind, axis)
    breaking = breaking & hit
    c = cellf.gather(1, idx[:, None, None].expand(-1, 1, 3)).squeeze(1)
    spawn = (c[:, 1] == C.LINE_Y) & (c[:, 2] == 0) & ((c[:, 0] == 0) | (c[:, 0] == C.LINE_LENGTH - 1))
    near = (pos - c).norm(dim=-1) <= C.SERVER_REACH + C.BUILD_REACH_SLACK
    breaking = breaking & ~spawn & near
    owner = torch.full((m.E,), p + 1, dtype=torch.long, device=m.device)
    m.world.remove(_scatter(m, envs, breaking), _scatter(m, envs, c.long()), owner)
