"""Scripted macro players: rules over the planner's options (macro.py).

They pick an option per decision like the trained bot does, so they run on
the same plans and pilot. Used as training opponents, as the teacher the bot
first imitates (TACTICIAN), and in the test set (rl/scenarios.py).

  idle       stands still
  rusher     PUSH all the way; swings when the opponent is in reach
  waller     like rusher, but walls an approaching opponent off with a ramp
  digger     like rusher, but breaks the bridge in front of an approaching
             opponent and the floor under them
  defender   holds its own half, attacks anyone who comes, chases runners
  tactician  attacks in reach (attacks step to the side, pilot.py FLANK_*),
             chases when they would score first, walls them off when they'd
             win the race, otherwise pushes (GO_AROUND: walks around them on a
             side lane when they hold the bridge ahead). (Breaking the floor under them lost
             fights: with them in the hit box the swing hits them instead.)
Each takes the planner's info and the match and returns options (E, 2).
All but the tactician are SLOPPY: like a person's late reactions, a swing in
reach is only taken that share of decisions (the rest keep walking).
"""

import torch

from . import macro as M
from . import spaces as S

IDLE, RUSHER, WALLER, DIGGER, DEFENDER, TACTICIAN = range(6)
NAMES = ("idle", "rusher", "waller", "digger", "defender", "tactician")
NUDGE_AHEAD = M.NUDGE + 2  # one raw step toward mirrored +x, no jump
SWING_DIST = 1.6
ENGAGE_DIST = 2.0  # the tactician takes on anyone this close (a lane over counts) instead of walking on
WALL_NEAR, WALL_FAR = 1.8, 4.0
DIG_NEAR, DIG_FAR = 1.5, 3.5
UNDER_DIST = 2.4
DEFEND_X = 7.0
RAMP_AHEAD = M.BUILD + 4  # a ramp toward mirrored +x: a wall for whoever comes the other way
# Off: with it the tactician never lost but stalemated the waller, digger,
# defender and itself over 45 s rounds (rl/skeval.py --seconds 45); without it, it
# beats the waller about half the time. AROUND stays an option the bot can learn.
GO_AROUND = False
AROUND_FAR = 4.5  # m: an opponent this close ahead on the bridge gets walked around on a side lane
RACE_MARGIN = 2.0  # m: the tactician races when it is this much closer to scoring
SLOPPY = 0.5  # share of in-reach decisions a scripted (non-tactician) player swings on


class Senses:
    """What the rules read, per player row (B = E * 2)."""

    def __init__(self, m, info):
        B = m.E * 2
        self.mask = info["mask"].reshape(B, M.COUNT)
        mx = torch.stack([S.mirror_x(m.pos[:, p, 0], p) for p in (0, 1)], 1)  # each in its own frame
        self.my_x = mx.reshape(B)
        their = mx.flip(1).reshape(B)  # the opponent's x in its own frame
        self.opp_x = S.LAST_X - their  # ... and in mine
        self.my_left = S.LAST_X - self.my_x  # to their spawn
        self.opp_left = their.new_tensor(S.LAST_X) - their  # to my spawn
        d = m.pos.flip(1) - m.pos
        self.dist = d.norm(dim=-1).reshape(B)
        self.dy = d[..., 1].reshape(B)
        self.ahead = self.opp_x - self.my_x  # > 0: the opponent is between me and their spawn
        self.opp_live = (~m.pending.flip(1)).reshape(B)
        self.live = info["mask"].reshape(B, M.COUNT)[:, M.NUDGE]
        self.can_attack = m.can_attack.reshape(B)
        self.quota = m.world.quota.reshape(B)

    def ok(self, opt: int) -> torch.Tensor:
        return self.mask[:, opt]


def _pick(rules, B: int, device) -> torch.Tensor:
    """First rule whose condition holds wins; WAIT if none."""
    out = torch.full((B,), M.WAIT, dtype=torch.long, device=device)
    done = torch.zeros(B, dtype=torch.bool, device=device)
    for cond, opt in rules:
        take = cond & ~done
        out = torch.where(take, opt, out)
        done |= take
    return out


def act(kind: int, m, info) -> torch.Tensor:
    s = Senses(m, info)
    B, dev = s.my_x.shape[0], s.my_x.device
    if kind == IDLE:
        return torch.full((m.E, 2), M.WAIT, dtype=torch.long, device=dev)
    near = s.opp_live & (s.dist < (ENGAGE_DIST if kind == TACTICIAN and GO_AROUND else SWING_DIST)) & s.ok(M.ATTACK) & s.can_attack
    if kind != TACTICIAN:
        near &= torch.rand(B, device=dev) < SLOPPY
    coming = s.opp_live & (s.ahead > 0)
    rules = []
    if kind == DIGGER:
        rules.append((s.opp_live & (s.dist < UNDER_DIST) & s.ok(M.BREAK), M.BREAK))  # the floor under them
    rules.append((near, M.ATTACK))
    if kind == WALLER or kind == TACTICIAN:
        wall = coming & (s.ahead > WALL_NEAR) & (s.ahead < WALL_FAR) & s.ok(RAMP_AHEAD) & (s.quota >= 6)
        if kind == TACTICIAN:
            wall &= s.opp_left < s.my_left + RACE_MARGIN  # only when they'd win the race
        rules.append((wall, RAMP_AHEAD))
    if kind == DIGGER:
        dig = coming & (s.ahead > DIG_NEAR) & (s.ahead < DIG_FAR) & s.ok(M.BREAK + 1)
        rules.append((dig, M.BREAK + 1))
    if kind == DEFENDER:
        passed = s.opp_live & (s.ahead < 0)
        rules.append((passed & s.ok(M.CHASE), M.CHASE))
        rules.append(((s.my_x > DEFEND_X) & s.ok(M.RETREAT), M.RETREAT))
        rules.append((coming & (s.ahead < 3.0) & s.ok(M.CHASE), M.CHASE))
        rules.append(((s.my_x < DEFEND_X - 1) & s.ok(M.PUSH), M.PUSH))
        return _pick(rules, B, dev).view(m.E, 2)
    if kind == TACTICIAN:
        # They'd score first: go after them (unless I'm clearly winning the race).
        threat = s.opp_live & (s.opp_left + RACE_MARGIN < s.my_left)
        rules.append((threat & s.ok(M.CHASE), M.CHASE))
        if GO_AROUND:
            # In the way on the bridge: build a side lane past them instead of trading hits.
            # Not when they stand on their spawn: that's my goal, and a lane can't end there.
            blocked = coming & (s.ahead < AROUND_FAR) & (s.dy.abs() < 1.2) & (s.opp_x < S.LAST_X - 3.0) & (s.quota >= 3) & s.ok(M.AROUND)
            rules.append((blocked, M.AROUND))
    rules.append((s.ok(M.PUSH), M.PUSH))
    rules.append((s.ok(M.CHASE), M.CHASE))
    rules.append((s.live, NUDGE_AHEAD))
    return _pick(rules, B, dev).view(m.E, 2)


def act_mixed(kinds: torch.Tensor, m, info) -> torch.Tensor:
    """kinds (E, 2) long (-1 = not scripted): each row's own rules."""
    out = torch.full((m.E, 2), M.WAIT, dtype=torch.long, device=m.device)
    for k in range(len(NAMES)):
        sel = kinds == k
        if bool(sel.any()):
            out = torch.where(sel, act(k, m, info), out)
    return out
