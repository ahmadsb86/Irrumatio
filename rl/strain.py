"""Skill-bot training: imitate the scripted tactician, then PPO against a mix of
itself, its past snapshots and the scripted players (rl/tactics.py).

    python -m rl.strain --run skill1 --minutes 60

Phase 1 (--bc-minutes): the learner's slots follow the tactician (later its own
choices half the time, DAgger style) and the network learns to pick what the
tactician would. Phase 2: PPO, with an imitation term that fades to zero over
--bc-fade of the remaining time down to --bc-floor, so it never drifts far. Rewards: env.Rewards events plus zero-sum
race and build-point leads. Writes runs/<run>/log.jsonl, ckpt.pt (the latest)
and best.pt (the best phase-2 win rate against the scripted players).
"""

import argparse
import copy
import json
import time

import torch
from torch.distributions import Categorical

from sim import fast

from . import mobs
from . import ppo
from . import tactics as T
from .env import Rewards
from .menv import MacroEnv
from .nmenv import NativeMacroEnv
from .mnet import MacroPolicy
from .train import RUNS, cool_down
from .viz import hook

REWARDS = Rewards(progress=0.0, build_used=0.0, race=3.0, quota_lead=0.5, suicide_early=1.5, suicide_late=1.5)
SELF, SNAP = -1, -2  # opponent codes; >= 0 is a scripted kind
OPP_MIX = {SELF: 0.30, SNAP: 0.25, T.TACTICIAN: 0.15, T.WALLER: 0.08, T.DIGGER: 0.08, T.RUSHER: 0.06, T.DEFENDER: 0.06, T.IDLE: 0.02}
MAX_SNAPS = 24
EMA = 0.03


def parse() -> argparse.Namespace:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--minutes", type=float, default=60.0)
    ap.add_argument("--bc-minutes", type=float, default=20.0)
    ap.add_argument("--bc-fade", type=float, default=0.5, help="share of the PPO time the imitation term fades over")
    ap.add_argument("--bc-floor", type=float, default=0.1, help="imitation weight left after the fade")
    ap.add_argument("--envs", type=int, default=8192)
    ap.add_argument("--steps", type=int, default=8)
    ap.add_argument("--snapshot-every", type=int, default=5)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--resume", action="store_true")
    ap.add_argument("--max-gpu-temp", type=int, default=80)
    ap.add_argument("--record-minutes", type=float, default=25.0, help="record rounds for python -m rl.viz in the last N minutes")
    ap.add_argument("--record-matches", type=int, default=8)
    ap.add_argument("--record-envs", type=int, default=6)
    ap.add_argument("--native", action="store_true", help="the compiled sim and macro bot on the CPU (rl/nmenv.py)")
    return ap.parse_args()


class Trainer:
    def __init__(self, a):
        self.a, self.dev = a, torch.device("cuda")
        self.dir = RUNS / a.run
        self.dir.mkdir(parents=True, exist_ok=True)
        torch.manual_seed(a.seed)
        fast.enable()
        self.s = ppo.Settings(steps=a.steps, gamma=0.99, lr=3e-4, lr_end=5e-5, entropy=0.005, entropy_end=0.002)
        self.env = (NativeMacroEnv if a.native else MacroEnv)(a.envs, self.dev, seed=a.seed, rewards=REWARDS)
        self.env.shaping = 0.0
        self.env.late = 1.0
        self.policy = MacroPolicy().to(self.dev)
        self.opt = torch.optim.Adam(self.policy.parameters(), lr=self.s.lr, eps=1e-5)
        self.snaps: list[MacroPolicy] = []
        self.snap_score: list[float] = []
        self.g = torch.Generator(device=self.dev).manual_seed(a.seed + 7)
        E = a.envs
        self.opp = torch.full((E,), SELF, dtype=torch.long, device=self.dev)
        self.snap_idx = torch.zeros(E, dtype=torch.long, device=self.dev)
        self.side = torch.zeros(E, dtype=torch.long, device=self.dev)
        self.score = {name: 0.5 for name in T.NAMES}
        T_, N = a.steps, 2 * E
        self.buf = ppo.Buffer(T_, N, mobs.SIZE, self.dev, act_dims=1)
        self.label = torch.zeros(T_, N, dtype=torch.long, device=self.dev)
        self.update_n, self.minutes_before, self.phase = 0, 0.0, 1
        self.assign(torch.ones(E, dtype=torch.bool, device=self.dev))
        if a.resume:
            ck = torch.load(self.dir / "ckpt.pt", map_location=self.dev, weights_only=False)
            self.policy.load_state_dict(ck["policy"])
            self.opt.load_state_dict(ck["opt"])
            self.update_n, self.minutes_before, self.phase = ck["update"], ck["minutes"], ck["phase"]

    # --- opponents --------------------------------------------------------------

    def assign(self, mask: torch.Tensor) -> None:
        E = self.a.envs
        codes = list(OPP_MIX)
        w = torch.tensor([OPP_MIX[c] for c in codes], device=self.dev)
        if not self.snaps:
            w[codes.index(SNAP)] = 0.0
        pick = torch.tensor(codes, device=self.dev)[torch.multinomial(w, E, replacement=True, generator=self.g)]
        self.opp = torch.where(mask, pick, self.opp)
        if self.snaps:
            pw = torch.tensor([(1.0 - s) ** 2 + 0.05 for s in self.snap_score], device=self.dev)
            si = torch.multinomial(pw, E, replacement=True, generator=self.g)
            self.snap_idx = torch.where(mask, si, self.snap_idx)
        side = torch.randint(0, 2, (E,), generator=self.g, device=self.dev)
        self.side = torch.where(mask, side, self.side)

    def learner_rows(self) -> torch.Tensor:
        both = (self.opp == SELF)[:, None]
        mine = torch.arange(2, device=self.dev)[None, :] == self.side[:, None]
        return both | mine

    @torch.no_grad()
    def act(self, obs: torch.Tensor):
        """(option (E, 2), logp, value, tactician label (E, 2)) for every slot."""
        E = self.a.envs
        m, info = self.env.m, self.env.info
        flat = obs.reshape(2 * E, -1)
        logits, value = self.policy(flat)
        d = Categorical(logits=logits)
        option = d.sample()
        logp = d.log_prob(option)
        teacher = T.act(T.TACTICIAN, m, info).to(self.dev)  # (the native env's match is on the CPU)
        if self.phase == 1:
            follow = torch.rand(E, 2, generator=self.g, device=self.dev) < self.follow_share()
            option = torch.where(follow.reshape(-1), teacher.reshape(-1), option)
        option = option.view(E, 2)
        # Opponent slots.
        other = (~self.learner_rows())
        kinds = torch.where(self.opp >= 0, self.opp, -1)[:, None].expand(E, 2)
        scripted = T.act_mixed(torch.where(other, kinds, -1).to(m.device), m, info).to(self.dev)
        option = torch.where(other & (kinds >= 0), scripted, option)
        for i, snap in enumerate(self.snaps):
            envs = torch.nonzero((self.opp == SNAP) & (self.snap_idx == i)).squeeze(1)
            if envs.numel():
                p = 1 - self.side[envs]
                a, _, _ = snap.act(obs[envs, p].float())
                option[envs, p] = a[:, 0]
        logp = d.log_prob(option.reshape(-1))
        return option, logp, value, teacher

    def follow_share(self) -> float:
        """Phase 1: the share of learner moves the tactician makes (1 -> 0.5)."""
        t = (time.time() - self.t0) / 60 / max(1e-6, self.a.bc_minutes)
        return max(0.5, 1.0 - t)

    # --- the loop -----------------------------------------------------------------

    def rollout(self, obs):
        E, buf = self.a.envs, self.buf
        res = {"rounds": 0, "draws": 0, "hits": 0.0, "kills": 0.0, "ring_outs": 0.0, "suicides": 0.0, "builds": 0.0}
        for t in range(self.a.steps):
            learn = self.learner_rows()
            option, logp, value, teacher = self.act(obs)
            hook.options(self, option)
            buf.obs[t], buf.act[t] = obs.reshape(2 * E, -1).half(), option.view(-1, 1)
            buf.logp[t], buf.value[t], buf.learn[t] = logp, value, learn.reshape(-1)
            self.label[t] = teacher.reshape(-1)
            obs, r, done, info = self.env.step(option, torch.ones(E, 2, dtype=torch.bool, device=self.dev))
            buf.reward[t] = r.reshape(-1)
            buf.done[t] = done[:, None].expand(E, 2).reshape(-1)
            lf = learn.float()
            for k in ("hits", "kills", "ring_outs", "suicides"):
                res[k] += float((info[k].float() * lf).sum())
            res["builds"] += float(info["builds"].sum())
            n = int(done.sum())
            res["rounds"] += n
            res["draws"] += int((done & (info["winner"] < 0)).sum())
            self.record(done, info["winner"])
            self.assign(done)
            hook.titles(self)
        _, _, last_value, _ = self.act(obs)
        return obs, last_value, res

    def record(self, done: torch.Tensor, winner: torch.Tensor) -> None:
        envs = torch.nonzero(done & (self.opp != SELF)).squeeze(1)
        if envs.numel() == 0:
            return
        r = torch.where(winner[envs] == self.side[envs], 1.0, torch.where(winner[envs] < 0, 0.5, 0.0))
        for code, res, si in zip(self.opp[envs].tolist(), r.tolist(), self.snap_idx[envs].tolist()):
            if code == SNAP:
                if si < len(self.snap_score):
                    self.snap_score[si] = self.snap_score[si] * (1 - EMA) + res * EMA
            else:
                n = T.NAMES[code]
                self.score[n] = self.score[n] * (1 - EMA) + res * EMA

    def update(self, last_value, bc_coef: float, frac: float) -> dict:
        """PPO (skipped in phase 1) plus bc_coef x cross-entropy to the tactician's choice."""
        s, buf = self.s, self.buf
        adv, ret = buf.advantages(last_value, s)
        keep = buf.learn.reshape(-1)
        obs = buf.obs.reshape(-1, buf.obs.shape[-1])[keep]
        act = buf.act.reshape(-1)[keep]
        lab = self.label.reshape(-1)[keep]
        old = buf.logp.reshape(-1)[keep]
        adv, ret = adv.reshape(-1)[keep], ret.reshape(-1)[keep]
        adv = (adv - adv.mean()) / (adv.std() + 1e-8)
        pg_w = 0.0 if self.phase == 1 else 1.0
        lr = s.lr + (s.lr_end - s.lr) * frac
        for grp in self.opt.param_groups:
            grp["lr"] = lr
        ent_coef = s.entropy + (s.entropy_end - s.entropy) * frac
        n = obs.shape[0]
        size = max(1, n // s.minibatches)
        st = {"pg": 0.0, "vl": 0.0, "ent": 0.0, "bc": 0.0, "agree": 0.0, "kl": 0.0}
        cnt = 0
        for _ in range(s.epochs):
            order = torch.randperm(n, device=obs.device)
            for i in range(0, n, size):
                idx = order[i : i + size]
                logits, value = self.policy(obs[idx].float())
                d = Categorical(logits=logits)
                logp = d.log_prob(act[idx])
                ratio = torch.exp(logp - old[idx])
                a = adv[idx]
                pg = -torch.min(ratio * a, ratio.clamp(1 - s.clip, 1 + s.clip) * a).mean()
                vl = (value - ret[idx]).square().mean()
                ent = d.entropy().mean()
                bc = -d.log_prob(lab[idx]).mean()
                loss = pg_w * (pg - ent_coef * ent) + s.value_coef * vl + bc_coef * bc
                self.opt.zero_grad(set_to_none=True)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(self.policy.parameters(), s.max_grad)
                self.opt.step()
                with torch.no_grad():
                    st["pg"] += pg.item()
                    st["vl"] += vl.item()
                    st["ent"] += ent.item()
                    st["bc"] += bc.item()
                    st["agree"] += (logits.argmax(-1) == lab[idx]).float().mean().item()
                    st["kl"] += (old[idx] - logp).mean().item()
                cnt += 1
        return {k: round(v / cnt, 4) for k, v in st.items()}

    def save(self) -> None:
        torch.save(
            {"policy": self.policy.state_dict(), "opt": self.opt.state_dict(), "update": self.update_n,
             "minutes": self.minutes_before + (time.time() - self.t0) / 60, "phase": self.phase},
            self.dir / "ckpt.pt",
        )

    def keep_best(self) -> None:
        """Phase 2: copy the weights to best.pt when the win rate against the
        scripted players (idle left out) beats the best so far."""
        sc = sum(v for k, v in self.score.items() if k != "idle") / (len(self.score) - 1)
        self.p2 = getattr(self, "p2", 0) + (self.phase == 2)
        if self.p2 >= 3 and sc > getattr(self, "best", -1.0):  # the win EMAs need a few updates to forget phase 1
            self.best = sc
            torch.save({"policy": self.policy.state_dict(), "update": self.update_n, "score": sc}, self.dir / "best.pt")

    def run(self) -> None:
        a = self.a
        self.t0 = time.time()
        budget = a.minutes * 60 - (self.minutes_before * 60)
        obs = self.env.observe()
        log = open(self.dir / "log.jsonl", "a")
        print(f"[strain] {a.run}: {a.envs} matches, budget {a.minutes} min (imitation {a.bc_minutes})", flush=True)
        last_ckpt = time.time()
        while time.time() - self.t0 < budget:
            el = time.time() - self.t0 + self.minutes_before * 60
            if self.phase == 1 and el > a.bc_minutes * 60:
                self.phase = 2
            hook.maybe_start(self, el)
            ppo_t = max(0.0, (el - a.bc_minutes * 60) / max(1.0, a.minutes * 60 - a.bc_minutes * 60))
            bc_coef = 1.0 if self.phase == 1 else a.bc_floor + max(0.0, 1.0 - ppo_t / a.bc_fade) * (0.5 - a.bc_floor)
            t_roll, ticks0 = time.time(), self.env.clock
            obs, last_value, res = self.rollout(obs)
            tps = (self.env.clock - ticks0) * a.envs / (time.time() - t_roll)
            st = self.update(last_value, bc_coef, ppo_t)
            self.update_n += 1
            if self.phase == 2 and self.update_n % a.snapshot_every == 0:
                snap = copy.deepcopy(self.policy).eval()
                for p in snap.parameters():
                    p.requires_grad_(False)
                self.snaps.append(snap)
                self.snap_score.append(0.5)
                if len(self.snaps) > MAX_SNAPS:
                    self.snaps.pop(0)
                    self.snap_score.pop(0)
                    self.snap_idx = (self.snap_idx - 1).clamp(min=0)
            row = {"update": self.update_n, "minutes": round(el / 60, 2), "phase": self.phase, "bc_coef": round(bc_coef, 3),
                   "ticks_per_s": round(tps), **res, **st, "win": {k: round(v, 3) for k, v in self.score.items()},
                   "snaps": [round(v, 2) for v in self.snap_score]}
            log.write(json.dumps(row) + "\n")
            log.flush()
            wr = " ".join(f"{k[:4]}={v:.2f}" for k, v in self.score.items())
            print(f"[strain] u{self.update_n} {el / 60:.1f}m p{self.phase} {tps:,.0f} t/s rounds {res['rounds']} draws {res['draws']} "
                  f"hits {res['hits']:.0f} kills {res['kills']:.0f} ring {res['ring_outs']:.0f} | agree {st['agree']:.2f} ent {st['ent']:.2f} | {wr}", flush=True)
            self.keep_best()
            cool_down(a.max_gpu_temp)
            if time.time() - last_ckpt > 300:
                self.save()
                last_ckpt = time.time()
        self.save()
        hook.finish(self)
        print("[strain] done", flush=True)


def main() -> None:
    Trainer(parse()).run()


if __name__ == "__main__":
    main()
