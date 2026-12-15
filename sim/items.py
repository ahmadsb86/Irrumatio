"""Smoke and impulse grenades: charging, throwing, flight, smoke clouds and
the impulse blast. Mirrors PlayerInput's charge (player/player_input.gd),
player_smoke_net.gd / player_impulse_net.gd (the server's checks),
ThrownSmoke (the flight), SmokeThrow (cloud cells), SmokeCloud (its time)
and ImpulseThrow (the push).

Each player has one grenade slot per type (GRENADES order: smoke, impulse):
a new throw replaces one still in the air, as spawn_thrown_* frees the old.
A grenade thrown this tick first flies next tick (it is added to the tree
while the tick's physics is already running). Clouds live in CLOUDS slots
per env and block sight only (sight.py), not movement, building or hits.
"""

import torch

from . import config as C
from . import combat
from . import movement
from .rays import piece_hit
from .consts import any_true, const

F64 = torch.float64
INF = float("inf")
SMOKE_G, IMPULSE_G = 0, 1  # grenade slot per type
CLOUDS = 8


def can_throw(m, p: int) -> torch.Tensor:
    """HeldItems.can_throw for the held item (the bat: always, no bat throw in the sim)."""
    item = m.item[:, p]
    return (item == C.BAT) | ((item == C.SMOKE) & (m.smoke_left[:, p] > 0)) | ((item == C.IMPULSE) & (m.impulse_left[:, p] > 0))


def heavy_stunned(m, p: int) -> torch.Tensor:
    return (m.stun_left[:, p] > 0) & m.stun_heavy[:, p]


def charging(m, p: int) -> torch.Tensor:
    return m.charge_time[:, p] >= 0


def cancel_check(m, p: int, event: torch.Tensor) -> None:
    """Start of every PlayerInput.handle call: a charge stops when the item
    changed, it can't be thrown, or a heavy stun is on."""
    stop = event & ((m.item[:, p] != m.charge_item[:, p]) | ~can_throw(m, p) | heavy_stunned(m, p))
    cancel(m, p, stop)


def cancel(m, p: int, mask: torch.Tensor) -> None:
    m.charge_time[:, p] = torch.where(mask, -1.0, m.charge_time[:, p])


def start_charge(m, p: int, mask: torch.Tensor) -> None:
    go = mask & ~charging(m, p) & ~heavy_stunned(m, p) & can_throw(m, p)
    m.charge_item[:, p] = torch.where(go, m.item[:, p], m.charge_item[:, p])
    m.charge_time[:, p] = torch.where(go, 0.0, m.charge_time[:, p])


def release(m, p: int, mask: torch.Tensor) -> None:
    """_release_throw: a grenade being charged is thrown (the bat throw is left out)."""
    go = mask & (m.charge_item[:, p] != C.BAT) & charging(m, p)
    if not any_true(go):
        return
    power = (m.charge_time[:, p] / C.MAX_CHARGE_TIME).clamp(0.0, 1.0).float()
    cancel(m, p, go)
    server = go & ~heavy_stunned(m, p) & ~m.pending[:, p]
    smoke = server & (m.charge_item[:, p] == C.SMOKE) & (m.smoke_left[:, p] > 0)
    impulse = server & (m.charge_item[:, p] == C.IMPULSE) & (m.impulse_left[:, p] > 0)
    eye = combat.camera_pos(m.pos[:, p], m.yaw[:, p])
    d = combat.look_dir(m.yaw[:, p], m.pitch[:, p])
    origin = eye + d * C.FORWARD_OFFSET
    vel = d * (C.GRENADE_MIN_SPEED + (C.GRENADE_MAX_SPEED - C.GRENADE_MIN_SPEED) * power)[:, None]
    m.smoke_left[:, p] -= smoke.long()
    m.impulse_left[:, p] -= impulse.long()
    for g, launched in ((SMOKE_G, smoke), (IMPULSE_G, impulse)):
        l3 = launched[:, None]
        m.gren_pos[:, p, g] = torch.where(l3, origin, m.gren_pos[:, p, g])
        m.gren_vel[:, p, g] = torch.where(l3, vel, m.gren_vel[:, p, g])
        m.gren_age[:, p, g] = torch.where(launched, 0.0, m.gren_age[:, p, g])
        m.gren_fly[:, p, g] |= launched
        m.gren_fresh[:, p, g] |= launched


def drop(m, p: int, mask: torch.Tensor) -> None:
    """request_smoke_here: a cloud on the cell the player stands in (its synced position)."""
    go = mask & (m.smoke_left[:, p] > 0) & ~heavy_stunned(m, p) & ~m.pending[:, p]
    cell = landing_cell(m.sync_pos[:, p] - const([0.0, C.FEET_BELOW_ORIGIN, 0.0], m.device), torch.zeros_like(m.sync_pos[:, p]))
    go = go & (cell[:, 1] >= C.RESPAWN_Y)
    m.smoke_left[:, p] -= go.long()
    add_cloud(m, go, cell)


def landing_cell(pos: torch.Tensor, vel: torch.Tensor) -> torch.Tensor:
    """SmokeThrow.landing_cell: (E, 3) float cell, backed off along the flight."""
    n = vel.norm(dim=-1, keepdim=True)
    back = torch.where(n > 0.01, pos - vel / n.clamp(min=1e-12) * C.LAND_BACKOFF, pos)
    return torch.stack([torch.round(back[:, 0]), torch.floor(back[:, 1] + C.FLOOR_EPSILON), torch.round(back[:, 2])], -1)


def add_cloud(m, mask: torch.Tensor, cell: torch.Tensor) -> None:
    """A cloud at `cell` in each masked env: into a free slot, else the oldest."""
    if not any_true(mask):
        return
    score = torch.where(m.cloud_on, m.cloud_age, torch.full_like(m.cloud_age, INF))
    slot = score.argmax(1)
    hot = (torch.arange(CLOUDS, device=m.device) == slot[:, None]) & mask[:, None]
    m.cloud_base.copy_(torch.where(hot[..., None], cell.long()[:, None, :], m.cloud_base))
    m.cloud_age.copy_(torch.where(hot, 0.0, m.cloud_age))
    m.cloud_on |= hot


def fly(m, p: int, cell, kind, axis) -> None:
    """ThrownSmoke._physics_process for player p's grenades, after p's physics.
    cell / kind / axis: every piece (E, P, ...)."""
    for g in (SMOKE_G, IMPULSE_G):
        go = m.gren_fly[:, p, g] & ~m.gren_fresh[:, p, g]
        if not any_true(go):
            continue
        m.gren_age[:, p, g] = torch.where(go, m.gren_age[:, p, g] + C.DT, m.gren_age[:, p, g])
        vel = m.gren_vel[:, p, g].clone()
        vel[:, 1] -= C.THROW_GRAVITY * C.DT
        vel = torch.where(go[:, None], vel, m.gren_vel[:, p, g])
        start = m.gren_pos[:, p, g]
        step = vel * C.DT
        t = piece_hit(cell, kind, axis, start, step).amin(-1)
        wall = go & (t <= 1.0)
        end = start + step * torch.where(wall, t, torch.ones_like(t))[:, None]
        m.gren_vel[:, p, g] = vel
        m.gren_pos[:, p, g] = torch.where(go[:, None], end, start)
        landed = go & (wall | (end[:, 1] < C.RESPAWN_Y) | (m.gren_age[:, p, g] > C.MAX_FLIGHT_TIME))
        m.gren_fly[:, p, g] &= ~landed
        live = landed & (end[:, 1] >= C.RESPAWN_Y)
        if g == SMOKE_G:
            add_cloud(m, live, landing_cell(end, vel))
        else:
            blast(m, live, end)


def blast(m, mask: torch.Tensor, at: torch.Tensor) -> None:
    """_on_impulse_landed: every player within reach (not waiting to respawn)
    is pushed away and up, and its knockback window starts."""
    if not any_true(mask):
        return
    for q in (0, 1):
        off = m.pos[:, q] - at
        hit = mask & ~m.pending[:, q] & (off.norm(dim=-1) <= C.IMPULSE_RADIUS)
        away = torch.stack([off[:, 0], torch.zeros_like(off[:, 0]), off[:, 2]], -1)
        n = away.norm(dim=-1, keepdim=True)
        away = torch.where(n < 0.05, torch.zeros_like(away), away / n.clamp(min=1e-12))
        v = away + const([0.0, C.IMPULSE_LIFT, 0.0], m.device)
        push = v / v.norm(dim=-1, keepdim=True) * C.IMPULSE_STRENGTH
        m.vel[:, q] += torch.where(hit[:, None], push, torch.zeros_like(push))
        s = movement.MoveState(m.respawn_left[:, q], m.kb_timer[:, q], m.knocked_back[:, q], m.fov[:, q])
        movement.start_knockback(s, hit)
        m.kb_timer[:, q], m.knocked_back[:, q] = s.knockback_timer, s.knocked_back


def refill(m, p: int, mask: torch.Tensor) -> None:
    m.smoke_left[:, p] = torch.where(mask, C.SMOKE_PER_LIFE, m.smoke_left[:, p])
    m.impulse_left[:, p] = torch.where(mask, C.IMPULSE_PER_LIFE, m.impulse_left[:, p])


def idle(m) -> None:
    """Phase D (the idle frame): charges grow (PlayerInput.tick) and clouds age (SmokeCloud)."""
    m.charge_time = torch.where(m.charge_time >= 0, m.charge_time + C.DT, m.charge_time)
    m.cloud_age = torch.where(m.cloud_on, m.cloud_age + C.DT, m.cloud_age)
    m.cloud_on &= m.cloud_age < C.CLOUD_TIME
    m.gren_fresh[:] = False


def cloud_boxes(m):
    """(lo (E, K, 3), hi (E, K, 3), on (E, K)): each cloud's box (SmokeThrow.cloud_box)."""
    half = C.CLOUD_SIZE * 0.5
    centre = m.cloud_base.float() + const([0.0, 0.5, 0.0], m.device)
    return centre - half, centre + half, m.cloud_on
