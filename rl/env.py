"""Training rounds on the sim: decisions, rewards and curriculum starts.

A training round ends when someone scores (a win for them) or after
ROUND_SECONDS (a draw). Each round starts fresh, so every round can draw a
new opponent and a new kind of start. The real game's match rule (first to 5,
draw when too long) only matters to the in-game pilot, not to training.

Rewards (see the RL plan): event rewards are mirrored, so what one player
gains the other loses. Shaping (progress, builds stood on) is scaled by
`shaping`, which the trainer fades from 1 to 0; the suicide cost fades too.
"""

from dataclasses import dataclass

import torch

from sim import config as C
from sim.match import Match

from . import obs as O
from . import spaces as S


@dataclass
class Rewards:
    score: float = 10.0
    hit: float = 0.5  # per 20 damage: a hit is 0.5, a slam hit 1.0
    kill: float = 3.0
    ring_out: float = 3.0
    ring_out_window: float = 4.0  # seconds from the last hit taken to the fall report
    suicide_early: float = 3.0
    suicide_late: float = 1.0
    progress: float = 0.5  # for walking the whole bridge
    build_used: float = 0.2
    build_cap: int = 10  # build bonuses per round
    # Zero-sum potentials (never faded): change in (my progress - theirs) along the
    # bridge, deaths' jumps back to spawn included, and in (my build points - theirs).
    race: float = 0.0  # for a whole bridge's lead
    quota_lead: float = 0.0  # for a 45-point lead


# Start kinds and their chances early / late in training (the trainer blends them).
NORMAL, GAPS, RANDOM_POS, RANDOM_PIECES = range(4)
START_EARLY = (0.45, 0.25, 0.20, 0.10)
START_LATE = (0.70, 0.20, 0.05, 0.05)


class Env:
    def __init__(self, envs: int, device="cuda", round_seconds: float = 20.0, seed: int = 0, rewards: Rewards | None = None):
        self.E = envs
        self.device = torch.device(device)
        self.m = Match(envs, device=self.device, line=True)  # the macro bot is built around the old line
        self.r = rewards or Rewards()
        self.dec = S.Decoder(self.device)
        self.g = torch.Generator(device=self.device).manual_seed(seed)
        self.round_ticks = int(round_seconds * C.TICKS_PER_SECOND)
        self.ticks = torch.zeros(envs, dtype=torch.long, device=self.device)
        self.clock = 0
        self.last_hit = torch.full((envs, 2), -(10**9), dtype=torch.long, device=self.device)
        slots = self.m.world.kind.shape[1]
        self.stood = torch.zeros(envs, slots, dtype=torch.bool, device=self.device)
        self.seen_seq = self.m.world.seq.clone()
        self.build_bonus = torch.zeros(envs, 2, dtype=torch.long, device=self.device)
        self.last_action = torch.zeros(envs, 2, 5, dtype=torch.long, device=self.device)
        self.start_kind = torch.zeros(envs, dtype=torch.long, device=self.device)
        self.shaping = 1.0
        self.suicide = self.r.suicide_early
        self.late = 0.0  # 0..1: blends START_EARLY into START_LATE
        self.start_probs: list | None = None  # fixed start-kind chances, in place of the blend
        self.start_round(torch.ones(envs, dtype=torch.bool, device=self.device))

    # --- rounds -----------------------------------------------------------------

    def _rand(self, *shape) -> torch.Tensor:
        return torch.rand(*shape, generator=self.g, device=self.device)

    def _randint(self, lo: int, hi: int, *shape) -> torch.Tensor:
        return torch.randint(lo, hi, shape, generator=self.g, device=self.device)

    def start_round(self, mask: torch.Tensor) -> None:
        m = self.m
        m.reset(mask)
        self.ticks[mask] = 0
        self.last_hit[mask] = -(10**9)
        self.build_bonus[mask] = 0
        self.last_action[mask] = 0
        mix = self.start_probs or [e + (l - e) * self.late for e, l in zip(START_EARLY, START_LATE)]
        probs = torch.tensor(mix, device=self.device)
        kind = torch.multinomial(probs, self.E, replacement=True, generator=self.g)
        self.start_kind = torch.where(mask, kind, self.start_kind)
        self._gaps(mask & (kind == GAPS))
        self._random_positions(mask & (kind == RANDOM_POS))
        self._random_pieces(mask & (kind == RANDOM_PIECES))
        self.stood[mask] = False
        self.seen_seq = m.world.seq.clone()
        self.last_quota = m.world.quota.float().clone()

    def _gaps(self, mask: torch.Tensor) -> None:
        """1 to 4 missing line floors, never the spawn floors."""
        count = self._randint(1, 5, self.E)
        zeros = torch.zeros(self.E, dtype=torch.long, device=self.device)
        for i in range(4):
            x = self._randint(1, C.LINE_LENGTH - 1, self.E)
            cells = torch.stack([x, torch.full_like(x, C.LINE_Y), zeros], 1)
            self.m.world.remove(mask & (count > i), cells, zeros)

    def _random_positions(self, mask: torch.Tensor) -> None:
        m = self.m
        x = self._randint(0, C.LINE_LENGTH, self.E, 2).float()
        pos = torch.stack([x, torch.full_like(x, C.LINE_Y + C.SPAWN_HEIGHT), torch.zeros_like(x)], -1)
        m3 = mask[:, None, None].expand_as(m.pos)
        m.pos = torch.where(m3, pos, m.pos)
        m.sync_pos = torch.where(m3, pos, m.sync_pos)
        turn = (self._rand(self.E, 2) - 0.5) * 2.0  # up to about 57 degrees off the spawn yaw
        m.yaw = torch.where(mask[:, None], m.yaw + turn, m.yaw)

    def _random_pieces(self, mask: torch.Tensor) -> None:
        """3 to 8 extra pieces (nobody's) near the line: floors, side floors, ramps."""
        count = self._randint(3, 9, self.E)
        for i in range(8):
            x = self._randint(1, C.LINE_LENGTH - 1, self.E)
            y = self._randint(C.LINE_Y, C.LINE_Y + 3, self.E)
            z = self._randint(-2, 3, self.E)
            ramp = self._rand(self.E) < 0.5
            kind = torch.where(ramp, C.RAMP, C.FLOOR)
            rdir = self._randint(0, 4, self.E)
            cells = torch.stack([x, y, z], 1)
            self.m.world.add(mask & (count > i), cells, kind, rdir, torch.zeros_like(x))

    # --- a decision -------------------------------------------------------------

    def observe(self) -> torch.Tensor:
        return O.observe(self.m, self.ticks.float() / self.round_ticks, self.last_action)

    def step(self, actions: torch.Tensor):
        """actions (E, 2, 5) long. Returns (obs, reward (E, 2), done (E,), info)."""
        m = self.m
        before = {k: getattr(m, k).clone() for k in ("points", "hits", "slams", "deaths", "falls")}
        before_seq = m.world.seq.max(1).values
        before_x = torch.stack([S.mirror_x(m.pos[:, p, 0], p) for p in (0, 1)], 1)
        was_pending = m.pending.clone()
        held, press = self.dec.held(actions), self.dec.pressed(actions)
        dyaw, dpitch = self.dec.look(actions)
        for k in range(S.REPEAT):
            hits = m.hits.clone()
            m.full_step(held | press if k == 0 else held, dyaw, dpitch)
            self.clock += 1
            landed = m.hits > hits  # (E, 2): player p hit player 1 - p this tick
            self.last_hit = torch.where(landed.flip(1), self.clock, self.last_hit)
        self.ticks += S.REPEAT
        self.last_action = actions.clone()
        d = {k: getattr(m, k) - v for k, v in before.items()}
        reward, info = self._rewards(d, before_x, was_pending)
        scored = d["points"].sum(1) > 0
        done = scored | (self.ticks >= self.round_ticks)
        info["done"], info["winner"] = done, torch.where(d["points"][:, 0] > 0, 0, torch.where(d["points"][:, 1] > 0, 1, -1))
        info["start_kind"] = self.start_kind.clone()
        info["builds"] = m.world.seq.max(1).values - before_seq
        if bool(done.any()):
            self.start_round(done)
        return self.observe(), reward, done, info

    def _rewards(self, d: dict, before_x: torch.Tensor, was_pending: torch.Tensor):
        r, m = self.r, self.m
        f = lambda t: t.float()  # noqa: E731
        flip = lambda t: t.flip(1)  # noqa: E731
        hit_value = r.hit * (f(d["hits"]) + f(d["slams"]))
        fell = d["falls"] > 0
        ring = fell & (self.clock - self.last_hit <= int(r.ring_out_window * C.TICKS_PER_SECOND))
        suicide = fell & ~ring
        events = r.score * f(d["points"]) + hit_value + r.kill * f(flip(d["deaths"])) + r.ring_out * f(flip(ring))
        reward = events - flip(events) - self.suicide * f(suicide)
        # Progress along the bridge; a respawn (a jump in x) or a frozen player gets nothing.
        x = torch.stack([S.mirror_x(m.pos[:, p, 0], p) for p in (0, 1)], 1)
        dx = x - before_x
        moving = (dx.abs() < 1.5) & ~was_pending & ~m.pending
        progress = torch.where(moving, dx, 0.0) * (r.progress / S.LAST_X)
        used = self._builds_stood_on()
        reward = reward + self.shaping * (progress + r.build_used * f(used))
        if r.race or r.quota_lead:
            lead = (dx - flip(dx)) * (r.race / S.LAST_X)
            q = f(m.world.quota)
            dq = q - self.last_quota
            reward = reward + lead + (dq - flip(dq)) * (r.quota_lead / C.PLAYER_SHARE)
        self.last_quota = f(m.world.quota).clone()
        info = {
            "hits": d["hits"], "slams": d["slams"], "kills": flip(d["deaths"]), "ring_outs": flip(ring.long()),
            "suicides": suicide.long(), "builds_used": used.long(), "progress": progress,
        }
        return reward, info

    def _builds_stood_on(self) -> torch.Tensor:
        """(E, 2) bool: the player is standing on a piece it built, for the first
        time since the piece went up (and under the per-round cap)."""
        w, m = self.m.world, self.m
        fresh = w.seq != self.seen_seq  # a new piece in that slot
        self.stood &= ~fresh
        self.seen_seq = w.seq.clone()
        out = []
        centers = w.centers()
        for p in (0, 1):
            feet = m.pos[:, p] - torch.tensor([0.0, 0.45, 0.0], device=self.device)
            near = (centers - feet[:, None, :]).norm(dim=-1) < 0.75
            mine = near & (w.owner == p + 1) & (w.kind != C.EMPTY) & ~self.stood & m.on_floor[:, p, None]
            first = torch.zeros_like(mine)
            first.scatter_(1, mine.float().argmax(1, keepdim=True), True)
            first &= mine
            got = first.any(1) & (self.build_bonus[:, p] < self.r.build_cap)
            first &= got[:, None]
            self.stood |= first
            self.build_bonus[:, p] += got.long()
            out.append(got)
        return torch.stack(out, 1)
