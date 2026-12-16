"""Free-bot training: no macro options, no bridge, no imitation. PPO from
scratch in a league (rl/free/league.py), with the phased reward schedule of
rl/free/schedule.py.

    python -u -m rl.free.ftrain --run free1 --minutes 600

The matches are split into blocks that never change:
  40%  self play: both sides are the main agent
  40%  main vs league: 6 slots, each a frozen snapshot picked by PFSP (one
       slot re-picked every update); the main plays side 0 in even slots and
       side 1 in odd ones. In phase B slot 0 holds the main's snapshot from
       the start of B (the B -> C gate).
  20%  exploiter vs a frozen copy of the main (refreshed every 10 updates);
       an exploiter that wins 70% of 100+ games joins the league and restarts
       as a copy of the main.
Writes runs/<run>/log.jsonl (one row per update: phase, weights, win rates,
Elo, behaviour: sideways spread, heights, builds, item use, per-head entropy),
ckpt.pt and best.pt (the main at its best Elo).
"""

import argparse
import json
import time

import torch

from ..train import RUNS, cool_down
from . import schedule as S
from .fenv import ACTS, TERMS, FreeEnv
from .fnet import FreePolicy
from .fppo import Agent
from .league import League, frozen_copy

SLOTS = 6
SNAP_EVERY, MAIN_COPY_EVERY = 20, 10
EXP_WIN, EXP_MIN_GAMES, EXP_GIVE_UP = 0.7, 100, 120.0  # minutes


def parse():
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--minutes", type=float, default=600.0)
    ap.add_argument("--envs", type=int, default=4096)
    ap.add_argument("--steps", type=int, default=16)
    ap.add_argument("--epochs", type=int, default=3)
    ap.add_argument("--minibatch", type=int, default=16384)
    ap.add_argument("--threads", type=int, default=0)
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--resume", action="store_true")
    ap.add_argument("--max-gpu-temp", type=int, default=80)
    return ap.parse_args()


class Trainer:
    def __init__(self, a):
        self.a = a
        self.dev = torch.device("cuda")
        torch.manual_seed(a.seed)
        self.env = FreeEnv(a.envs, seed=a.seed + 1, threads=a.threads, device=self.dev)
        e = self.env
        self.sizes = {"flat": e.FLAT, "local": e.LOCAL, "arena": e.ARENA, "heads": e.HEAD_N}
        self.sched = S.Schedule(self.dev)
        self._layout()
        self.main = Agent(self.make_net(), self.main_rows, a.steps)
        self.exp = Agent(self.make_net(), self.exp_rows, a.steps)
        self.exp.net.load_state_dict(self.main.net.state_dict())
        self.league = League(a.seed)
        self.league.add(self.main.net, "main_u0")
        self.slot_member = [self.league.pool[0]] * SLOTS
        self.main_frozen = frozen_copy(self.main.net)
        self.update_n, self.minutes, self.best_elo = 0, 0.0, -1e9
        self.exp_since, self.exp_games, self.exp_wins, self.exp_n = 0.0, 0, 0, 0
        self.b_games, self.b_wins = 0, 0
        self.dir = RUNS / a.run
        self.dir.mkdir(parents=True, exist_ok=True)
        if a.resume:
            self.load()

    def make_net(self):
        return FreePolicy(self.sizes, len(S.GROUPS)).to(self.dev)

    def _layout(self):
        E, dev = self.a.envs, self.dev
        n_self, n_league = int(E * 0.4), int(E * 0.4)
        per = n_league // SLOTS
        main, self.slot_rows, self.slot_envs, self.slot_side = [], [], [], []
        for e in range(n_self):
            main += [e * 2, e * 2 + 1]
        for k in range(SLOTS):
            envs = list(range(n_self + k * per, n_self + (k + 1) * per))
            side = k % 2
            main += [e * 2 + side for e in envs]
            self.slot_rows.append(torch.tensor([e * 2 + 1 - side for e in envs], device=dev))
            self.slot_envs.append(torch.tensor(envs, device=dev))
            self.slot_side.append(side)
        x0 = n_self + SLOTS * per
        exp_envs = list(range(x0, E))
        self.exp_side = torch.tensor([e % 2 for e in exp_envs], device=dev)
        self.exp_envs = torch.tensor(exp_envs, device=dev)
        self.exp_rows = torch.tensor([e * 2 + e % 2 for e in exp_envs], device=dev)
        self.mf_rows = torch.tensor([e * 2 + 1 - e % 2 for e in exp_envs], device=dev)
        self.main_rows = torch.tensor(main, device=dev)
        self.row_env = torch.arange(E * 2, device=dev) // 2

    # --- one update ------------------------------------------------------------------
    def rollout(self):
        env, T = self.env, self.a.steps
        N = env.N
        stats = torch.zeros(len(TERMS), device=self.dev)
        acts = torch.zeros(len(ACTS), device=self.dev)
        moves = torch.zeros(4, device=self.dev)
        builds = torch.zeros(6, device=self.dev)
        games = []
        gamma_minutes = self.minutes
        for t in range(T):
            obs = env.observe()
            actions = torch.empty(N, len(env.HEAD_N), dtype=torch.long, device=self.dev)
            for ag in (self.main, self.exp):
                o = ag.sub(obs)
                a, lp, v = ag.net.act(o)
                ag.store(t, o, a, lp, v)
                actions[ag.rows] = a
            for k in range(SLOTS):
                rows = self.slot_rows[k]
                actions[rows] = self.slot_member[k].net.act({key: x[rows] for key, x in obs.items()})[0]
            actions[self.mf_rows] = self.main_frozen.act({key: x[self.mf_rows] for key, x in obs.items()})[0]
            terms, res, win = env.step(actions)
            rew = self.sched.rewards(terms, gamma_minutes)
            done = (res > 0)[self.row_env]
            for ag in (self.main, self.exp):
                ag.reward(t, rew, done)
            ma = self.main.act[t]
            stats += terms[self.main_rows].sum(0)
            acts += torch.bincount(ma[:, 6], minlength=len(ACTS)).float()
            moves += torch.bincount(ma[:, 0], minlength=4).float()
            builds += torch.bincount(ma[ma[:, 6] == 3, 7], minlength=6).float()
            games.append((res.clone(), win.clone()))
        with torch.no_grad():
            obs = env.observe()
            last = {ag: ag.net(ag.sub(obs))[1] for ag in (self.main, self.exp)}
        return last, stats, acts, moves, builds, games

    def results(self, games) -> dict:
        """League, gate and exploiter bookkeeping from the finished games."""
        scored, played = 0, 0
        for res, win in games:
            res, win = res.cpu(), win.cpu()
            for k in range(SLOTS):
                envs = self.slot_envs[k].cpu()
                r, w = res[envs], win[envs]
                side = self.slot_side[k]
                fin = r > 0
                for rr, ww in zip(r[fin].tolist(), w[fin].tolist()):
                    score = 0.5 if rr == 2 else (1.0 if ww == side else 0.0)
                    self.league.record(self.slot_member[k], score)
                    played += 1
                    scored += int(rr == 1 and ww == side)
                    if getattr(self.slot_member[k], "pinned", False):
                        self.b_games += 1
                        self.b_wins += int(score == 1.0)
            r, w = res[self.exp_envs.cpu()], win[self.exp_envs.cpu()]
            sides = self.exp_side.cpu()
            fin = r > 0
            self.exp_games += int(fin.sum())
            self.exp_wins += int(((r == 1) & (w == sides)).sum())
        return {"league_games": played, "score_rate": scored / played if played >= 20 else None}

    def league_step(self):
        u = self.update_n
        if u % SNAP_EVERY == 0:
            self.league.add(self.main.net, f"main_u{u}")
        k = u % SLOTS
        if not (self.sched.s.phase == "B" and k == 0 and getattr(self.slot_member[0], "pinned", False)):
            self.slot_member[k] = self.league.pick()
        if u % MAIN_COPY_EVERY == 0:
            self.main_frozen = frozen_copy(self.main.net)
        rate = self.exp_wins / max(1, self.exp_games)
        if self.exp_games >= EXP_MIN_GAMES and rate >= EXP_WIN:
            self.exp_n += 1
            self.league.add(self.exp.net, f"exploiter{self.exp_n}_u{u}")
            self._reset_exploiter()
        elif self.minutes - self.exp_since >= EXP_GIVE_UP:
            self._reset_exploiter()

    def _reset_exploiter(self):
        self.exp.net.load_state_dict(self.main.net.state_dict())
        self.exp.opt = torch.optim.Adam(self.exp.net.parameters(), lr=2.5e-4, eps=1e-5)
        self.exp_since, self.exp_games, self.exp_wins = self.minutes, 0, 0

    def phase_change(self):
        target, seconds = self.sched.game()
        self.env.configure(target, seconds, 0.3)
        self.env.stagger()
        if self.sched.s.phase == "B":  # pin the main as it starts B: the B -> C gate opponent
            m = self.league.add(self.main.net, f"b_start_u{self.update_n}")
            m.pinned = True
            self.slot_member[0] = m
            self.b_games, self.b_wins = 0, 0

    # --- the loop --------------------------------------------------------------------
    def run(self):
        a = self.a
        print(f"[free] {a.run}: {a.envs} matches, {self.main_rows.numel()} main rows, budget {a.minutes} min", flush=True)
        self.phase_change()
        last_temp = 0.0
        t_mark = time.time()
        while self.minutes < a.minutes:
            t0 = time.time()
            last, stats, acts, moves, builds, games = self.rollout()
            t_roll = time.time() - t0
            frac = self.minutes / a.minutes
            gamma = self.sched.gamma()
            st_main = self.main.update(last[self.main], gamma, epochs=a.epochs, minibatch=a.minibatch, frac=frac)
            st_exp = self.exp.update(last[self.exp], gamma, epochs=a.epochs, minibatch=a.minibatch, frac=frac)
            res = self.results(games)
            self.update_n += 1
            now = time.time()
            self.minutes += (now - t_mark) / 60.0
            t_mark = now
            b_win = self.b_wins / self.b_games if self.b_games else None
            if self.sched.advance(self.minutes, res["score_rate"], b_win, self.b_games):
                print(f"[free] phase -> {self.sched.s.phase} at {self.minutes:.1f} min", flush=True)
                self.phase_change()
            self.league_step()
            self.log(st_main, st_exp, stats, acts, moves, builds, res, b_win, t_roll, time.time() - t0)
            if self.update_n % 10 == 0:
                self.save()
            if time.time() - last_temp > 30:
                last_temp = time.time()
                cool_down(a.max_gpu_temp)
                t_mark = time.time()  # a cool-down pause isn't training time
        self.save()
        print(f"[free] {a.run}: done after {self.update_n} updates", flush=True)

    def log(self, st_main, st_exp, stats, acts, moves, builds, res, b_win, t_roll, t_all):
        dec = self.main_rows.numel() * self.a.steps
        s = {n: v for n, v in zip(TERMS, (stats / dec).tolist())}
        row = {
            "update": self.update_n, "minutes": round(self.minutes, 2), "phase": self.sched.s.phase,
            "weights": [round(w, 3) for w in self.sched.blend(self.minutes).tolist()],
            "decisions_per_s": round(self.env.N * self.a.steps / t_all), "rollout_s": round(t_roll, 2), "update_s": round(t_all, 2),
            "main_elo": round(self.league.main_elo, 1), "pool": len(self.league.pool),
            "league_games": res["league_games"], "score_rate": res["score_rate"], "b_gate_win": b_win, "b_games": self.b_games,
            "win_vs_slots": [round(m.win, 2) for m in self.slot_member],
            "exp_win": round(self.exp_wins / max(1, self.exp_games), 3), "exp_games": self.exp_games, "exploiters": self.exp_n,
            "per_decision": {k: round(v, 4) for k, v in s.items()},
            "acts": {n: round(v, 4) for n, v in zip(ACTS, (acts / acts.sum()).tolist())},
            "moves": [round(v, 3) for v in (moves / moves.sum()).tolist()],
            "builds": [round(v, 3) for v in (builds / builds.sum().clamp(min=1)).tolist()],
            "main": st_main, "exp": {k: st_exp[k] for k in ("pg", "vl", "kl")},
        }
        with open(self.dir / "log.jsonl", "a") as f:
            f.write(json.dumps(row) + "\n")
        print(f"[free] u{self.update_n} {self.minutes:.1f}m {row['phase']} elo {row['main_elo']} "
              f"score {res['score_rate']} |z| {s['abs_z']:.2f} h {s['height']:.2f} build {s['builds']:.3f} "
              f"acts {[round(v, 3) for v in row['acts'].values()]} ent {st_main['ent']} "
              f"{row['decisions_per_s']}/s", flush=True)
        if self.league.main_elo > self.best_elo and sum(m.games for m in self.league.pool) >= 50:
            self.best_elo = self.league.main_elo
            torch.save({"net": self.main.net.state_dict(), "sizes": self.sizes, "elo": self.best_elo,
                        "update": self.update_n}, self.dir / "best.pt")

    def save(self):
        torch.save({"main": self.main.state(), "exp": self.exp.state(), "league": self.league.state(),
                    "sched": vars(self.sched.s), "update": self.update_n, "minutes": self.minutes,
                    "best_elo": self.best_elo, "sizes": self.sizes,
                    "exp_n": self.exp_n, "b": (self.b_games, self.b_wins)}, self.dir / "ckpt.pt")

    def load(self):
        d = torch.load(self.dir / "ckpt.pt", map_location=self.dev, weights_only=False)
        self.main.load(d["main"])
        self.exp.load(d["exp"])
        self.league.load(d["league"], self.make_net)
        for k, v in d["sched"].items():
            setattr(self.sched.s, k, v)
        self.update_n, self.minutes, self.best_elo = d["update"], d["minutes"], d["best_elo"]
        self.exp_n, (self.b_games, self.b_wins) = d["exp_n"], d["b"]
        self.exp_since = self.minutes
        self.slot_member = [self.league.pick() for _ in range(SLOTS)]
        self.main_frozen = frozen_copy(self.main.net)
        print(f"[free] resumed at update {self.update_n}, {self.minutes:.1f} min, phase {self.sched.s.phase}", flush=True)


def main():
    Trainer(parse()).run()


if __name__ == "__main__":
    main()
