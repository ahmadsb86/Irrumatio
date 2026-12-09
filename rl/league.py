"""League training: who plays whom each round, for three learners at once.

Learners (AGENTS), each on its share of the matches:
  main             the bot we keep: plays itself, frozen league members
                   (picked more often the more it loses to them) and scripted bots;
  main exploiter   only plays the current main, to find what beats it; joins the
                   league and starts over (from main) once it wins JOIN_SCORE;
  league exploiter plays the whole league, to find holes no member covers; joins
                   the league at JOIN_SCORE and sometimes starts over.
Members are frozen copies: main every SNAPSHOT_EVERY updates, exploiters when they
join. Scripted bots (bots.py, old-style actions) are the curriculum's first rung:
main sees them a lot until it beats them, then rarely.
"""

import copy

import torch

from . import bots as B
from .mnet import MacroPolicy

MAIN, MAIN_EXPLOITER, LEAGUE_EXPLOITER = range(3)
AGENTS = ("main", "main_exploiter", "league_exploiter")
ENV_SHARE = (0.70, 0.15, 0.15)
SELF, LIVE_MAIN, BOT, MEMBER = -1, -2, 0, 100  # opponent codes; BOT + kind, MEMBER + index
MAX_MEMBERS = 64
EMA = 0.02
JOIN_SCORE = 0.70
JOIN_MIN_ROUNDS = 400
EXPLOITER_TIMEOUT = 300  # updates before an exploiter joins / restarts anyway
LEAGUE_RESET_CHANCE = 0.25
BOT_SHARE_EARLY, BOT_SHARE_LATE = 0.30, 0.05


def _frozen(policy: MacroPolicy) -> MacroPolicy:
    snap = copy.deepcopy(policy).eval()
    for p in snap.parameters():
        p.requires_grad_(False)
    return snap


class League:
    def __init__(self, envs: int, device, seed: int = 1):
        self.E, self.dev = envs, device
        self.g = torch.Generator(device=device).manual_seed(seed)
        bounds = torch.tensor(ENV_SHARE, device=device).cumsum(0) * envs
        idx = torch.arange(envs, device=device)
        self.agent = (idx[:, None] >= bounds[None, :-1].long()).sum(1)  # (E,) which learner each match trains
        self.opp = torch.full((envs,), SELF, dtype=torch.long, device=device)
        self.side = torch.zeros(envs, dtype=torch.long, device=device)
        self.members: list[MacroPolicy] = []
        self.member_names: list[str] = []
        self.score: dict[tuple[int, str], float] = {}  # (agent, opponent name) -> running score
        self.rounds: dict[tuple[int, str], int] = {}
        self.bot_share = BOT_SHARE_EARLY
        self.exploiter_age = [0, 0, 0]

    # --- members ------------------------------------------------------------

    def add_member(self, policy: MacroPolicy, name: str) -> None:
        self.members.append(_frozen(policy))
        self.member_names.append(name)
        if len(self.members) > MAX_MEMBERS:
            # Drop the oldest main snapshot (exploiters stay: they hold the tricks).
            drop = next(i for i, n in enumerate(self.member_names) if n.startswith("main"))
            self.members.pop(drop)
            self.member_names.pop(drop)
            gone = MEMBER + drop
            self.opp = torch.where(self.opp == gone, SELF, torch.where(self.opp > gone, self.opp - 1, self.opp))

    def name(self, code: int) -> str:
        if code == SELF:
            return "self"
        if code == LIVE_MAIN:
            return "main"
        if code < MEMBER:
            return B.NAMES[code - BOT]
        return self.member_names[code - MEMBER]

    def _member_weights(self, agent: int) -> torch.Tensor:
        """Prioritised fictitious self-play: members this agent loses to come up more."""
        w = [(1.0 - self.score.get((agent, n), 0.5)) ** 2 + 0.05 for n in self.member_names]
        return torch.tensor(w, device=self.dev)

    # --- assignment ---------------------------------------------------------

    def assign(self, mask: torch.Tensor) -> None:
        n = self.E
        u = torch.rand(n, generator=self.g, device=self.dev)
        bot = BOT + torch.randint(0, len(B.NAMES), (n,), generator=self.g, device=self.dev)
        opp = torch.full((n,), SELF, dtype=torch.long, device=self.dev)
        if self.members:
            for a in (MAIN, LEAGUE_EXPLOITER):
                pick = MEMBER + torch.multinomial(self._member_weights(a), n, replacement=True, generator=self.g)
                share = 0.5 if a == MAIN else 0.8
                opp = torch.where((self.agent == a) & (u < share), pick, opp)
        opp = torch.where((self.agent == MAIN) & (u >= 1.0 - self.bot_share), bot, opp)
        # The league exploiter fills in with the live main; the main exploiter only plays it.
        opp = torch.where((self.agent == LEAGUE_EXPLOITER) & (opp == SELF), LIVE_MAIN, opp)
        opp = torch.where(self.agent == MAIN_EXPLOITER, LIVE_MAIN, opp)
        side = torch.randint(0, 2, (n,), generator=self.g, device=self.dev)
        self.opp = torch.where(mask, opp, self.opp)
        self.side = torch.where(mask, side, self.side)

    def learner_rows(self) -> torch.Tensor:
        """(E, 2) the player slots the matches' learner controls (both in self-play)."""
        both = (self.opp == SELF)[:, None]
        one = torch.arange(2, device=self.dev)[None, :] == self.side[:, None]
        return both | one

    def macro_rows(self) -> torch.Tensor:
        """(E, 2) slots played with macro options (everyone but scripted bots)."""
        bot = ((self.opp >= BOT) & (self.opp < MEMBER))[:, None]
        other = torch.arange(2, device=self.dev)[None, :] != self.side[:, None]
        return ~(bot & other)

    @torch.no_grad()
    def opponent_options(self, obs: torch.Tensor, option: torch.Tensor, live: list) -> torch.Tensor:
        """Writes member / live-main options into `option` (E, 2) for non-learner slots."""
        other = 1 - self.side
        groups = [(LIVE_MAIN, live[MAIN])] + [(MEMBER + i, m) for i, m in enumerate(self.members)]
        for code, policy in groups:
            envs = torch.nonzero(self.opp == code).squeeze(1)
            if envs.numel() == 0:
                continue
            p = other[envs]
            a, _, _ = policy.act(obs[envs, p].float())
            option[envs, p] = a[:, 0]
        return option

    def bot_actions(self, m) -> torch.Tensor:
        """(E, 2, 5) old-style actions for the scripted bots' slots (zeros elsewhere)."""
        out = torch.zeros(self.E, 2, 5, dtype=torch.long, device=self.dev)
        other = 1 - self.side
        for kind in range(len(B.NAMES)):
            envs = self.opp == BOT + kind
            if not bool(envs.any()):
                continue
            for p in (0, 1):
                sel = envs & (other == p)
                if bool(sel.any()):
                    out[sel, p] = B.act(kind, m, p)[sel]
        return out

    # --- results ------------------------------------------------------------

    def record(self, done: torch.Tensor, winner: torch.Tensor) -> dict:
        """Running scores from finished non-self rounds; returns (agent, opp) -> (w, d, l)."""
        out = {}
        envs = torch.nonzero(done & (self.opp != SELF)).squeeze(1)
        if envs.numel() == 0:
            return out
        res = torch.where(winner[envs] == self.side[envs], 1.0, torch.where(winner[envs] < 0, 0.5, 0.0)).tolist()
        for a, o, r in zip(self.agent[envs].tolist(), self.opp[envs].tolist(), res):
            key = (a, self.name(o))
            self.score[key] = self.score.get(key, 0.5) * (1 - EMA) + r * EMA
            self.rounds[key] = self.rounds.get(key, 0) + 1
            w, d, lo = out.get(key, (0, 0, 0))
            out[key] = (w + (r == 1.0), d + (r == 0.5), lo + (r == 0.0))
        return out

    def exploiter_ready(self, agent: int) -> bool:
        """Whether an exploiter should join the league now (and start over)."""
        self.exploiter_age[agent] += 1
        if agent == MAIN_EXPLOITER:
            key = (agent, "main")
            good = self.score.get(key, 0) > JOIN_SCORE and self.rounds.get(key, 0) >= JOIN_MIN_ROUNDS
        else:
            keys = [(agent, n) for n in self.member_names] + [(agent, "main")]
            seen = [k for k in keys if self.rounds.get(k, 0) >= 20]
            good = bool(seen) and min(self.score[k] for k in seen) > JOIN_SCORE
            good &= sum(self.rounds.get(k, 0) for k in keys) >= JOIN_MIN_ROUNDS
        return good or self.exploiter_age[agent] >= EXPLOITER_TIMEOUT

    def restart(self, agent: int) -> None:
        self.exploiter_age[agent] = 0
        for k in [k for k in self.score if k[0] == agent]:
            self.score.pop(k)
            self.rounds.pop(k, None)

    def update_curriculum(self) -> float:
        """Fewer scripted bots for main as it beats them; returns 0..1 progress."""
        beaten = [min(1.0, max(0.0, (self.score.get((MAIN, n), 0.5) - 0.5) / 0.4)) for n in B.NAMES]
        t = sum(beaten) / len(beaten)
        self.bot_share = BOT_SHARE_EARLY + (BOT_SHARE_LATE - BOT_SHARE_EARLY) * t
        return t
