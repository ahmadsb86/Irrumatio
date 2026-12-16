"""League PPO with macro options on the GPU sim.

    python -m rl.mtrain --run macro1 --minutes 60
    python -m rl.mtrain --run macro1 --minutes 480 --resume

Three learners share one batch of matches (league.py). Writes runs/<run>/
log.jsonl (one line per update), ckpt.pt (every 10 minutes and at the end).
Shaping fades as in train.py: full until main beats idle (> 90%) and runner
(> 60%), then over --fade-decisions, then event rewards only.
"""

import argparse
import json
import time

import torch

from sim import fast

from . import bots as B
from . import league as L
from . import mobs
from . import ppo
from .menv import MacroEnv
from .nmenv import NativeMacroEnv
from .mnet import MacroPolicy
from .train import EVENTS, GATE, GATE_MIN_ROUNDS, RUNS, cool_down, gpu_temp
from .env import Rewards

# Macro options make building cheap, so a big "stood on your own build" bonus
# turned into farming builds; walking toward their spawn pays more instead.
SHAPING = Rewards(progress=2.0, build_used=0.05, build_cap=5)


def parse() -> argparse.Namespace:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--minutes", type=float, default=30.0)
    ap.add_argument("--envs", type=int, default=32768)
    ap.add_argument("--steps", type=int, default=8)
    ap.add_argument("--round-seconds", type=float, default=20.0)
    ap.add_argument("--snapshot-every", type=int, default=10, help="updates between main snapshots")
    ap.add_argument("--fade-decisions", type=float, default=60e6, help="main decisions to fade shaping over")
    ap.add_argument("--checkpoint-minutes", type=float, default=10.0)
    ap.add_argument("--resume", action="store_true")
    ap.add_argument("--no-compile", action="store_true")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--max-gpu-temp", type=int, default=80, help="pause training while the GPU is hotter (C)")
    ap.add_argument("--native", action="store_true", help="the compiled sim and macro bot on the CPU (rl/nmenv.py)")
    return ap.parse_args()


def bot_kinds(lg: L.League) -> torch.Tensor:
    """(E, 2) the scripted bot (bots.py kind) each slot plays, -1 = none."""
    bot = ((lg.opp >= L.BOT) & (lg.opp < L.MEMBER))[:, None] & ~lg.macro_rows()
    return torch.where(bot, (lg.opp - L.BOT)[:, None].expand_as(bot), -1)


class Trainer:
    def __init__(self, a: argparse.Namespace):
        self.a = a
        self.dir = RUNS / a.run
        self.dir.mkdir(parents=True, exist_ok=True)
        self.dev = torch.device("cuda")
        torch.manual_seed(a.seed)
        if not a.no_compile:
            fast.enable()
        self.s = ppo.Settings(steps=a.steps, gamma=0.99)
        env_cls = NativeMacroEnv if a.native else MacroEnv
        self.env = env_cls(a.envs, self.dev, a.round_seconds, seed=a.seed, rewards=SHAPING)
        self.league = L.League(a.envs, self.dev, seed=a.seed + 1)
        self.league.assign(torch.ones(a.envs, dtype=torch.bool, device=self.dev))
        self.policies = [MacroPolicy().to(self.dev) for _ in L.AGENTS]
        for p in self.policies[1:]:
            p.load_state_dict(self.policies[0].state_dict())
        self.opts = [torch.optim.Adam(p.parameters(), lr=self.s.lr, eps=1e-5) for p in self.policies]
        self.buf = ppo.Buffer(a.steps, 2 * a.envs, mobs.SIZE, self.dev, act_dims=1)
        self.row_agent = self.league.agent.repeat_interleave(2)  # (2E,) learner of each player slot's match
        self.update_n, self.decisions, self.minutes_before = 0, 0, 0.0
        self.stage, self.fade_start = 1, 0
        if a.resume:
            self.load()

    # --- checkpoints ------------------------------------------------------------

    def save(self) -> None:
        lg = self.league
        torch.save(
            {
                "policies": [p.state_dict() for p in self.policies], "opts": [o.state_dict() for o in self.opts],
                "members": [m.state_dict() for m in lg.members], "member_names": lg.member_names,
                "score": lg.score, "rounds": lg.rounds, "exploiter_age": lg.exploiter_age,
                "update": self.update_n, "decisions": self.decisions,
                "minutes": self.minutes_before + (time.time() - self.t0) / 60, "stage": self.stage,
                "fade_start": self.fade_start, "policy": self.policies[L.MAIN].state_dict(),
            },
            self.dir / "ckpt.pt",
        )

    def load(self) -> None:
        ck = torch.load(self.dir / "ckpt.pt", map_location=self.dev, weights_only=False)
        for p, sd in zip(self.policies, ck["policies"]):
            p.load_state_dict(sd)
        for o, sd in zip(self.opts, ck["opts"]):
            o.load_state_dict(sd)
        for sd, name in zip(ck["members"], ck["member_names"]):
            m = MacroPolicy().to(self.dev)
            m.load_state_dict(sd)
            self.league.add_member(m, name)
        lg = self.league
        lg.score, lg.rounds, lg.exploiter_age = ck["score"], ck["rounds"], ck["exploiter_age"]
        self.update_n, self.decisions = ck["update"], ck["decisions"]
        self.minutes_before, self.stage, self.fade_start = ck["minutes"], ck["stage"], ck["fade_start"]

    # --- curriculum and shaping ---------------------------------------------------

    def fade(self) -> float:
        lg = self.league
        bots_done = lg.update_curriculum()
        if self.stage == 1:
            ready = all(
                lg.score.get((L.MAIN, B.NAMES[k]), 0) > v and lg.rounds.get((L.MAIN, B.NAMES[k]), 0) >= GATE_MIN_ROUNDS
                for k, v in GATE.items()
            )
            if ready:
                self.stage, self.fade_start = 2, self.decisions
        if self.stage >= 2:
            t = min(1.0, (self.decisions - self.fade_start) / self.a.fade_decisions)
            if t >= 1.0:
                self.stage = 3
            e = self.env
            e.shaping, e.late = 1.0 - t, t
            e.suicide = e.r.suicide_early + (e.r.suicide_late - e.r.suicide_early) * t
        return bots_done

    def exploiters(self) -> list:
        joined = []
        lg = self.league
        for agent in (L.MAIN_EXPLOITER, L.LEAGUE_EXPLOITER):
            if not lg.exploiter_ready(agent):
                continue
            name = f"{L.AGENTS[agent]}{self.update_n}"
            lg.add_member(self.policies[agent], name)
            joined.append(name)
            restart = agent == L.MAIN_EXPLOITER or bool(torch.rand(1) < L.LEAGUE_RESET_CHANCE)
            if restart:
                self.policies[agent].load_state_dict(self.policies[L.MAIN].state_dict())
                self.opts[agent] = torch.optim.Adam(self.policies[agent].parameters(), lr=self.s.lr, eps=1e-5)
            lg.restart(agent)
        return joined

    # --- the loop ---------------------------------------------------------------

    def act(self, obs: torch.Tensor, learn: torch.Tensor):
        E = self.a.envs
        flat = obs.reshape(2 * E, -1)
        option = torch.zeros(2 * E, dtype=torch.long, device=self.dev)
        logp = torch.zeros(2 * E, device=self.dev)
        value = torch.zeros(2 * E, device=self.dev)
        rows = learn.reshape(-1)
        for a, policy in enumerate(self.policies):
            idx = torch.nonzero(rows & (self.row_agent == a)).squeeze(1)
            if idx.numel():
                o, lp, v = policy.act(flat[idx])
                option[idx], logp[idx], value[idx] = o[:, 0], lp, v
        option = self.league.opponent_options(obs, option.view(E, 2), self.policies)
        return option, logp, value

    def rollout(self, obs: torch.Tensor):
        E, buf, lg = self.a.envs, self.buf, self.league
        totals = {k: 0.0 for k in EVENTS}
        rounds = {"rounds": 0, "scored": 0, "draws": 0}
        results: dict = {}
        for t in range(self.a.steps):
            learn = lg.learner_rows()
            option, logp, value = self.act(obs, learn)
            buf.obs[t], buf.act[t] = obs.reshape(2 * E, -1).half(), option.view(-1, 1)
            buf.logp[t], buf.value[t], buf.learn[t] = logp, value, learn.reshape(-1)
            if self.a.native:  # the scripted bots run in C++
                obs, r, done, info = self.env.step(option, lg.macro_rows(), low_kinds=bot_kinds(lg))
            else:
                obs, r, done, info = self.env.step(option, lg.macro_rows(), low=lambda: lg.bot_actions(self.env.m))
            buf.reward[t] = r.reshape(-1)
            buf.done[t] = done[:, None].expand(E, 2).reshape(-1)
            main = (learn & (lg.agent == L.MAIN)[:, None]).float()
            for k in EVENTS:
                v = info[k].float()
                totals[k] += float((v * main).sum()) if v.dim() == 2 else float(v.sum())
            n = int(done.sum())
            draws = int((done & (info["winner"] < 0)).sum())
            rounds["rounds"] += n
            rounds["draws"] += draws
            rounds["scored"] += n - draws
            for k, (w, d, lo) in lg.record(done, info["winner"]).items():
                pw, pd, pl = results.get(k, (0, 0, 0))
                results[k] = (pw + w, pd + d, pl + lo)
            lg.assign(done)
        _, _, last_value = self.act(obs, lg.learner_rows())
        return obs, last_value, totals, rounds, results

    def run(self) -> None:
        a = self.a
        self.t0 = time.time()
        last_ckpt = self.t0
        budget = a.minutes * 60
        obs = self.env.observe()
        log = open(self.dir / "log.jsonl", "a")
        print(f"[mtrain] {a.run}: {a.envs} matches, {mobs.SIZE} inputs, budget {a.minutes} min", flush=True)
        while time.time() - self.t0 < budget:
            t_roll = time.time()
            ticks_before = self.env.clock
            obs, last_value, totals, rounds, results = self.rollout(obs)
            roll_s = time.time() - t_roll
            frac = min(1.0, (time.time() - self.t0) / budget)
            stats = {}
            for ag, (policy, opt) in enumerate(zip(self.policies, self.opts)):
                keep = self.buf.learn & (self.row_agent == ag)[None, :]
                if bool(keep.any()):
                    stats[L.AGENTS[ag]] = ppo.update(policy, opt, self.buf, last_value, self.s, frac, keep=keep)
            self.decisions += int((self.buf.learn & (self.row_agent == L.MAIN)[None, :]).sum())
            self.update_n += 1
            bots_done = self.fade()
            joined = self.exploiters()
            if self.update_n % a.snapshot_every == 0:
                self.league.add_member(self.policies[L.MAIN], f"main{self.update_n}")
            lg = self.league
            row = {
                "update": self.update_n, "minutes": round(self.minutes_before + (time.time() - self.t0) / 60, 2),
                "decisions": self.decisions, "ticks_per_s": round((self.env.clock - ticks_before) * a.envs / roll_s),
                "stage": self.stage, "shaping": round(self.env.shaping, 3), "bot_share": round(lg.bot_share, 3),
                "bots_beaten": round(bots_done, 3), **rounds, **totals, "joined": joined,
                "win_rate": {f"{L.AGENTS[k[0]]}:{k[1]}": round(v, 3) for k, v in lg.score.items()},
                "results": {f"{L.AGENTS[k[0]]}:{k[1]}": v for k, v in results.items()},
                "members": len(lg.members), "stats": stats,
            }
            log.write(json.dumps(row) + "\n")
            log.flush()
            wr = " ".join(f"{n}={lg.score.get((L.MAIN, n), 0.5):.2f}" for n in B.NAMES)
            ex = " ".join(f"{L.AGENTS[k][:6]}={lg.score.get((k, 'main'), 0.5):.2f}" for k in (1, 2))
            print(
                f"[mtrain] u{self.update_n} {row['minutes']:.1f}m {row['ticks_per_s']:,} t/s rounds {rounds['rounds']} "
                f"scored {rounds['scored']} hits {totals['hits']:.0f} falls {totals['suicides']:.0f} "
                f"builds {totals['builds']:.0f} ent {stats['main']['entropy']:.2f} stage {self.stage} | {wr} | {ex}"
                + (f" | joined {joined}" if joined else ""),
                flush=True,
            )
            temp = gpu_temp()
            if temp is not None and self.update_n % 10 == 0:
                print(f"[mtrain] GPU {temp} C", flush=True)
            cool_down(a.max_gpu_temp)
            if time.time() - last_ckpt > a.checkpoint_minutes * 60:
                self.save()
                last_ckpt = time.time()
        self.save()
        print("[mtrain] done", flush=True)


def main() -> None:
    Trainer(parse()).run()


if __name__ == "__main__":
    main()
