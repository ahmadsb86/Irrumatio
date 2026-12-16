"""One match per environment, two players each, stepped one physics tick at a time.

A tick runs in the same order as the game under ReplayDriver:
  A. inputs, player 1 then player 2: item keys, the attack release (throws a
     charged grenade), one press (floor / ramp / light / heavy: build, swing,
     break, charge or drop a smoke), then looking;
  B. physics, player 1 then player 2: the server's score check, the stun
     wearing off, movement, build ground time, fall report, then that
     player's grenades in flight (smoke clouds, impulse blasts);
  C. (the state is read here, like ReplayRecorder);
  D. the idle frame: SceneTreeTimers (swing cooldown, respawn countdown,
     respawn grace), throw charges, cloud ages.
Timers and countdowns are float64, like GDScript's floats, so they run out on
the same tick as in the game.
"""

import torch

from . import config as C
from .consts import const
from . import items
from . import match_actions as A
from .body import Bodies
from .movement import MoveState, physics_step
from .world import World, gather_near, ordered

F64 = torch.float64
INF = float("inf")

# Action bits (same as ReplayClip).
from .match_actions import ATTACK, EQUIP_BAT, EQUIP_BUILD, EQUIP_IMPULSE, EQUIP_SMOKE, FLOOR_KEY, HEAVY, RAMP_KEY, RELEASE  # noqa: E402,F401


class Match:
    def __init__(self, envs: int, device="cpu", slots: int = 96, line: bool = False):
        self.E = envs
        self.device = torch.device(device)
        self.world = World.new(envs, slots, self.device, line)
        z = lambda *s, dt=torch.float32: torch.zeros(envs, 2, *s, dtype=dt, device=self.device)  # noqa: E731
        self.pos, self.vel = z(3), z(3)
        self.yaw, self.pitch = z(), z()
        self.on_floor, self.on_wall, self.on_ceiling = z(dt=torch.bool), z(dt=torch.bool), z(dt=torch.bool)
        self.floor_normal, self.wall_normal = z(3), z(3)
        self.respawn_left, self.kb_timer = z(dt=F64), z(dt=F64)
        self.knocked_back = z(dt=torch.bool)
        self.fov = z()
        self.health, self.points = z(), z(dt=torch.long)
        self.pending = z(dt=torch.bool)
        self.item, self.last_build = z(dt=torch.long), z(dt=torch.long)
        self.stun_left, self.stun_heavy = z(dt=F64), z(dt=torch.bool)
        self.smoke_left, self.impulse_left = z(dt=torch.long), z(dt=torch.long)
        self.charge_time, self.charge_item = z(dt=F64), z(dt=torch.long)
        g = lambda *s, dt=torch.float32: torch.zeros(envs, 2, 2, *s, dtype=dt, device=self.device)  # noqa: E731
        self.gren_pos, self.gren_vel, self.gren_age = g(3), g(3), g(dt=F64)
        self.gren_fly, self.gren_fresh = g(dt=torch.bool), g(dt=torch.bool)
        self.cloud_base = torch.zeros(envs, items.CLOUDS, 3, dtype=torch.long, device=self.device)
        self.cloud_age = torch.zeros(envs, items.CLOUDS, dtype=F64, device=self.device)
        self.cloud_on = torch.zeros(envs, items.CLOUDS, dtype=torch.bool, device=self.device)
        self.can_attack = z(dt=torch.bool)
        self.cooldown, self.respawn_timer, self.grace_timer = z(dt=F64), z(dt=F64), z(dt=F64)
        self.grounded, self.fall_timer = z(dt=F64), z(dt=F64)
        self.sync_pos, self.sync_vel = z(3), z(3)
        self.hits, self.slams, self.deaths, self.falls = z(dt=torch.long), z(dt=torch.long), z(dt=torch.long), z(dt=torch.long)
        self.near_overflow = z(dt=torch.long)  # ticks / builds with more pieces in range than the sim looked at
        self.tick = 0
        self.reset()

    @property
    def build_equipped(self) -> torch.Tensor:
        return self.item == C.BUILD

    def env_mask(self, mask=None) -> torch.Tensor:
        if mask is None:
            return torch.ones(self.E, dtype=torch.bool, device=self.device)
        return mask

    def spawn_pos(self) -> torch.Tensor:
        p = const([[0.0, C.LINE_Y + C.SPAWN_HEIGHT, 0.0], [C.LINE_LENGTH - 1.0, C.LINE_Y + C.SPAWN_HEIGHT, 0.0]], self.device)
        return p[None].expand(self.E, 2, 3)

    def spawn_yaw(self) -> torch.Tensor:
        return const(list(C.SPAWN_YAW), self.device)[None].expand(self.E, 2)

    def reset(self, mask=None) -> None:
        """A fresh match (start of a replay: both players just spawned)."""
        m = self.env_mask(mask)
        m2 = m[:, None].expand(self.E, 2)
        m3 = m[:, None, None].expand(self.E, 2, 3)
        self.world.reset(m)
        self.pos = torch.where(m3, self.spawn_pos(), self.pos)
        self.yaw = torch.where(m2, self.spawn_yaw(), self.yaw)
        for name in ("vel", "pitch", "floor_normal", "wall_normal", "sync_vel", "respawn_left", "kb_timer", "grounded", "fall_timer"):
            t = getattr(self, name)
            setattr(self, name, torch.where(m3 if t.dim() == 3 else m2, torch.zeros_like(t), t))
        for name in ("on_floor", "on_wall", "on_ceiling", "knocked_back", "pending", "stun_heavy"):
            setattr(self, name, getattr(self, name) & ~m2)
        for name in ("points", "hits", "slams", "deaths", "falls", "item", "charge_item"):
            setattr(self, name, torch.where(m2, 0, getattr(self, name)))
        self.stun_left = torch.where(m2, 0.0, self.stun_left)
        self.charge_time = torch.where(m2, -1.0, self.charge_time)
        self.smoke_left = torch.where(m2, C.SMOKE_PER_LIFE, self.smoke_left)
        self.impulse_left = torch.where(m2, C.IMPULSE_PER_LIFE, self.impulse_left)
        self.gren_fly &= ~m[:, None, None]
        self.gren_fresh &= ~m[:, None, None]
        self.cloud_on &= ~m[:, None]
        self.sync_pos = torch.where(m3, self.pos, self.sync_pos)
        self.fov = torch.where(m2, C.CAMERA_START_FOV, self.fov)
        self.health = torch.where(m2, C.MAX_HEALTH, self.health)
        self.last_build = torch.where(m2, C.FLOOR, self.last_build)
        self.can_attack = self.can_attack | m2
        for name in ("cooldown", "respawn_timer", "grace_timer"):
            setattr(self, name, torch.where(m2, INF, getattr(self, name)))

    def apply_start(self, env: int, starts: list, pieces: list) -> None:
        """A replay clip's start: extra pieces (nobody's), then player overrides
        (ReplayDriver._set_up). sync_pos keeps the spawn, as in the game."""
        for x, y, z, kind in pieces:
            mask = torch.zeros(self.E, dtype=torch.bool, device=self.device)
            mask[env] = True
            cells = torch.tensor([[x, y, z]] * self.E, dtype=torch.long, device=self.device)
            k = C.RAMP if kind.startswith("ramp") else C.FLOOR
            r = 0
            if k == C.RAMP:
                dx, _, dz = (int(v) for v in kind.split(":")[1].split(","))
                r = C.AXES.index((dx, dz))
            full = lambda v: torch.full((self.E,), v, dtype=torch.long, device=self.device)  # noqa: E731
            self.world.add(mask, cells, full(k), full(r), full(0))
        for p, s in enumerate(starts):
            if s is None:
                continue
            self.pos[env, p] = torch.tensor(s["pos"], device=self.device)
            self.yaw[env, p] = float(s["yaw"])
            self.pitch[env, p] = float(s.get("pitch", 0.0))
            self.vel[env, p] = 0.0

    # --- server helpers -------------------------------------------------------

    def server_respawn(self, mask: torch.Tensor, p: int, restart: bool = False) -> None:
        """player.gd _server_respawn: freeze, full health and grenades, respawn in
        3 s. A `restart` (a point) starts the countdown over even when one is
        running, and cancels that one's end (its grace too)."""
        m = mask if restart else mask & ~self.pending[:, p]
        self.pending[:, p] |= m
        self.health[:, p] = torch.where(m, C.MAX_HEALTH, self.health[:, p])
        items.refill(self, p, m)
        # respawn_countdown: no stun, the owner freezes, a charging throw is lost.
        self.stun_left[:, p] = torch.where(m, 0.0, self.stun_left[:, p])
        items.cancel(self, p, m)
        self.respawn_left[:, p] = torch.where(m, C.RESPAWN_DELAY, self.respawn_left[:, p])
        self.respawn_timer[:, p] = torch.where(m, C.RESPAWN_DELAY, self.respawn_timer[:, p])
        self.grace_timer[:, p] = torch.where(m, INF, self.grace_timer[:, p])

    def stun(self, mask: torch.Tensor, p: int, heavy: torch.Tensor) -> None:
        """set_stunned: STUN_TIME, light or heavy; a heavy one drops a charging throw."""
        self.stun_left[:, p] = torch.where(mask, C.STUN_TIME, self.stun_left[:, p])
        self.stun_heavy[:, p] = torch.where(mask, heavy, self.stun_heavy[:, p])
        items.cancel(self, p, mask & heavy)

    def take_damage(self, mask: torch.Tensor, p: int, amount: torch.Tensor) -> None:
        h = torch.where(mask, (self.health[:, p] - amount).clamp(min=0.0), self.health[:, p])
        self.health[:, p] = h
        dead = mask & (h <= 0.0)
        self.deaths[:, p] += dead.long()
        self.server_respawn(dead, p)

    # --- the tick -------------------------------------------------------------

    def step(self, bits: torch.Tensor, dyaw: torch.Tensor, dpitch: torch.Tensor) -> None:
        """One physics tick. bits (E, 2) long, dyaw / dpitch (E, 2) radians."""
        ray_max = A.build_ray_lengths(self)
        for p in (0, 1):
            A.inputs(self, p, bits[:, p], dyaw[:, p], dpitch[:, p], ray_max[:, p])
        pieces = None
        for p in (0, 1):
            self._score_check(p)
            self.stun_left[:, p] = (self.stun_left[:, p] - C.DT).clamp(min=0.0)
            self._physics(p, bits[:, p])
            if bool(self.gren_fly[:, p].any()):
                if pieces is None:
                    cell, kind, rdir, _ = ordered(self.world, torch.arange(self.E, device=self.device))
                    pieces = (cell.float(), kind, const(list(C.AXES), self.device)[rdir])
                items.fly(self, p, *pieces)
        self.tick += 1

    def _score_check(self, p: int) -> None:
        cell_x = C.LINE_LENGTH - 1.0 if p == 0 else 0.0
        off = self.sync_pos[:, p] - const([cell_x, C.LINE_Y, 0.0], self.device)
        stands = (
            (off[:, 0].abs() <= 0.5)
            & (off[:, 2].abs() <= 0.5)
            & (off[:, 1] >= C.STAND_MIN)
            & (off[:, 1] <= C.STAND_MAX)
            & (self.sync_vel[:, p, 1].abs() <= C.MAX_VERTICAL_SPEED)
        )
        scored = stands & ~self.pending[:, p]
        self.points[:, p] += scored.long()
        for q in (0, 1):
            self.server_respawn(scored, q, restart=True)  # everyone comes back together

    def _physics(self, p: int, bits: torch.Tensor) -> None:
        b = Bodies(
            pos=self.pos[:, p], vel=self.vel[:, p], yaw=self.yaw[:, p], on_floor=self.on_floor[:, p],
            on_wall=self.on_wall[:, p], on_ceiling=self.on_ceiling[:, p],
            floor_normal=self.floor_normal[:, p], wall_normal=self.wall_normal[:, p],
        )
        s = MoveState(self.respawn_left[:, p], self.kb_timer[:, p], self.knocked_back[:, p], self.fov[:, p])
        envs = torch.arange(self.E, device=self.device)
        near = gather_near(self.world, envs, b.pos, C.NEAR_PHYSICS)
        self.near_overflow[:, p] += near.crowded.long()
        physics_step(b, s, near, bits, torch.ones(self.E, dtype=torch.bool, device=self.device))
        self.pos[:, p], self.vel[:, p] = b.pos, b.vel
        self.on_floor[:, p], self.on_wall[:, p], self.on_ceiling[:, p] = b.on_floor, b.on_wall, b.on_ceiling
        self.floor_normal[:, p], self.wall_normal[:, p] = b.floor_normal, b.wall_normal
        self.respawn_left[:, p], self.kb_timer[:, p] = s.respawn_left, s.knockback_timer
        self.knocked_back[:, p], self.fov[:, p] = s.knocked_back, s.fov
        self.sync_pos[:, p], self.sync_vel[:, p] = b.pos, b.vel
        self.grounded[:, p] = torch.where(b.on_floor, self.grounded[:, p] + C.DT, 0.0)
        self.fall_timer[:, p] -= C.DT
        report = (b.pos[:, 1] < C.RESPAWN_Y) & (self.fall_timer[:, p] <= 0.0)
        low = report & (self.sync_pos[:, p, 1] < C.RESPAWN_Y + C.FALL_SLACK)
        self.falls[:, p] += (low & ~self.pending[:, p]).long()
        self.server_respawn(low, p)
        self.fall_timer[:, p] = torch.where(report, C.FALL_REPORT_INTERVAL, self.fall_timer[:, p])

    def run_timers(self) -> None:
        """Phase D: SceneTreeTimers, ticked in the idle frame after physics."""
        dt = C.DT
        self.cooldown -= dt
        done = self.cooldown <= 0
        self.can_attack |= done
        self.cooldown = torch.where(done, INF, self.cooldown)
        self.grace_timer -= dt
        done = self.grace_timer <= 0
        self.pending &= ~done
        self.grace_timer = torch.where(done, INF, self.grace_timer)
        self.respawn_timer -= dt
        done = self.respawn_timer <= 0
        self.respawn_timer = torch.where(done, INF, self.respawn_timer)
        d3 = done[..., None].expand_as(self.pos)
        self.pos = torch.where(d3, self.spawn_pos(), self.pos)
        self.vel = torch.where(d3, torch.zeros_like(self.vel), self.vel)
        self.yaw = torch.where(done, self.spawn_yaw(), self.yaw)
        self.respawn_left = torch.where(done, 0.0, self.respawn_left)
        self.kb_timer = torch.where(done, 0.0, self.kb_timer)
        self.knocked_back &= ~done
        for p in (0, 1):  # respawn_rpc: grenades back, a charging throw dropped
            items.refill(self, p, done[:, p])
            items.cancel(self, p, done[:, p])
        items.idle(self)
        # The grace timer starts now; it isn't ticked until the next frame.
        self.grace_timer = torch.where(done, C.RESPAWN_SYNC_GRACE, self.grace_timer)

    def full_step(self, bits, dyaw, dpitch) -> None:
        """step + run_timers: one whole frame."""
        self.step(bits, dyaw, dpitch)
        self.run_timers()

    def rows(self) -> torch.Tensor:
        """(E, 2, 24) the state in ReplayRecorder.FIELDS order."""
        f = lambda t: t.float()  # noqa: E731
        return torch.stack(
            [
                self.pos[..., 0], self.pos[..., 1], self.pos[..., 2],
                self.vel[..., 0], self.vel[..., 1], self.vel[..., 2],
                self.yaw, self.pitch, f(self.on_floor), self.health, f(self.points),
                f(self.respawn_left), f(self.pending), self.fov, f(self.build_equipped),
                f(self.kb_timer), f(self.grounded), f(self.can_attack),
                f(self.stun_left), f(self.stun_heavy & (self.stun_left > 0)), f(self.item),
                f(self.smoke_left), f(self.impulse_left), f(self.charge_time.clamp(min=-1.0)),
            ],
            -1,
        )
