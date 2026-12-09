"""Self-play PPO on the GPU sim.

    python -m rl.train --run test30 --minutes 30
    python -m rl.train --run night1 --minutes 480 --resume

Writes runs/<run>/log.jsonl (one line per update), ckpt.pt (every 10
minutes and at the end) and policy snapshots inside the checkpoint.
Reward fading (see the RL plan): stage 1 keeps full shaping until the learner
beats idle (> 90%) and runner (> 60%); stage 2 fades it over --fade-decisions;
stage 3 is event rewards only.
"""

import argparse
import json
import subprocess
import time
from pathlib import Path

import torch

from sim import fast

from . import bots as B
from . import obs as O
from . import ppo
from .env import Env
from .net import Policy
from .pool import Pool

RUNS = Path(__file__).resolve().parent.parent / "runs"
GATE = {B.IDLE: 0.9, B.RUNNER: 0.6}
GATE_MIN_ROUNDS = 100
EVENTS = ("hits", "slams", "kills", "ring_outs", "suicides", "builds_used", "builds")


def gpu_temp() -> int | None:
    try:
        out = subprocess.run(
            ["nvidia-smi", "--query-gpu=temperature.gpu", "--format=csv,noheader"], capture_output=True, text=True, timeout=10
        )
        return int(out.stdout.split()[0])
    except (OSError, ValueError, IndexError, subprocess.TimeoutExpired):
        return None


def cool_down(limit: int) -> None:
    """Waits while the GPU is above `limit` C, until it is 5 C under it."""
    t = gpu_temp()
    if t is None or t <= limit:
        return
    print(f"[train] GPU at {t} C (limit {limit}): pausing to cool down", flush=True)
    while t is not None and t > limit - 5:
        time.sleep(30)
        t = gpu_temp()
    print(f"[train] GPU back to {t} C, resuming", flush=True)


def parse() -> argparse.Namespace:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", required=True)
    ap.add_argument("--minutes", type=float, default=30.0)
    ap.add_argument("--envs", type=int, default=8192)
    ap.add_argument("--steps", type=int, default=8)
    ap.add_argument("--round-seconds", type=float, default=20.0)
    ap.add_argument("--snapshot-every", type=int, default=10, help="updates between snapshots")
    ap.add_argument("--fade-decisions", type=float, default=100e6, help="learner decisions to fade shaping over")
    ap.add_argument("--checkpoint-minutes", type=float, default=10.0)
    ap.add_argument("--resume", action="store_true")
    ap.add_argument("--no-compile", action="store_true")
    ap.add_argument("--seed", type=int, default=0)
    ap.add_argument("--max-gpu-temp", type=int, default=80, help="pause training while the GPU is hotter (C)")
    return ap.parse_args()


class Trainer:
    def __init__(self, a: argparse.Namespace):
        self.a = a
        self.dir = RUNS / a.run
        self.dir.mkdir(parents=True, exist_ok=True)
        self.dev = torch.device("cuda")
        torch.manual_seed(a.seed)
        if not a.no_compile:
            fast.enable()
        self.s = ppo.Settings(steps=a.steps)
        self.env = Env(a.envs, self.dev, a.round_seconds, seed=a.seed)
        self.pool = Pool(a.envs, self.dev, seed=a.seed + 1)
        self.pool.assign(torch.ones(a.envs, dtype=torch.bool, device=self.dev))
        self.policy = Policy().to(self.dev)
        self.opt = torch.optim.Adam(self.policy.parameters(), lr=self.s.lr, eps=1e-5)
        self.buf = ppo.Buffer(a.steps, 2 * a.envs, O.SIZE, self.dev)
        self.update_n, self.decisions, self.minutes_before = 0, 0, 0.0
        self.stage, self.fade_start = 1, 0
        if a.resume:
            self.load()

    # --- checkpoints ------------------------------------------------------------

    def save(self) -> None:
        torch.save(
            {
                "policy": self.policy.state_dict(), "opt": self.opt.state_dict(),
                "snapshots": [s.state_dict() for s in self.pool.snapshots], "snap_ids": self.pool.snap_ids,
                "score": self.pool.score, "update": self.update_n, "decisions": self.decisions,
                "minutes": self.minutes_before + (time.time() - self.t0) / 60, "stage": self.stage,
                "fade_start": self.fade_start,
            },
            self.dir / "ckpt.pt",
        )

    def load(self) -> None:
        ck = torch.load(self.dir / "ckpt.pt", map_location=self.dev, weights_only=False)
        self.policy.load_state_dict(ck["policy"])
        self.opt.load_state_dict(ck["opt"])
        for sd, uid in zip(ck["snapshots"], ck["snap_ids"]):
            p = Policy().to(self.dev)
            p.load_state_dict(sd)
            self.pool.add_snapshot(p, uid)
        self.pool.score = ck["score"]
        self.update_n, self.decisions = ck["update"], ck["decisions"]
        self.minutes_before, self.stage, self.fade_start = ck["minutes"], ck["stage"], ck["fade_start"]

    # --- reward fading ----------------------------------------------------------

    def fade(self) -> None:
        if self.stage == 1:
            ready = all(self.pool.score.get(k, 0) > v and self.pool.rounds.get(k, 0) >= GATE_MIN_ROUNDS for k, v in GATE.items())
            if ready:
                self.stage, self.fade_start = 2, self.decisions
        if self.stage >= 2:
            t = min(1.0, (self.decisions - self.fade_start) / self.a.fade_decisions)
            if t >= 1.0:
                self.stage = 3
            e = self.env
            e.shaping, e.late = 1.0 - t, t
            e.suicide = e.r.suicide_early + (e.r.suicide_late - e.r.suicide_early) * t

    # --- the loop ---------------------------------------------------------------

    def rollout(self, obs: torch.Tensor):
        E, buf = self.a.envs, self.buf
        totals = {k: 0.0 for k in EVENTS}
        rounds = {"rounds": 0, "scored": 0, "draws": 0}
        results: dict = {}
        reward_sum = 0.0
        for t in range(self.a.steps):
            flat = obs.reshape(2 * E, -1)
            a, logp, v = self.policy.act(flat)
            a = a.view(E, 2, 5)
            self.pool.opponent_actions(self.env.m, obs, a)
            learn = self.pool.learner_mask()
            buf.obs[t], buf.act[t], buf.logp[t], buf.value[t] = flat.half(), a.view(-1, 5), logp, v
            buf.learn[t] = learn.reshape(-1)
            obs, r, done, info = self.env.step(a)
            buf.reward[t] = r.reshape(-1)
            buf.done[t] = done[:, None].expand(E, 2).reshape(-1)
            reward_sum += float((r * learn).sum())
            for k in EVENTS:
                totals[k] += float(info[k].sum())
            n = int(done.sum())
            rounds["rounds"] += n
            rounds["draws"] += int((done & (info["winner"] < 0)).sum())
            rounds["scored"] += n - int((done & (info["winner"] < 0)).sum())
            for k, (w, d, lo) in self.pool.record(done, info["winner"]).items():
                pw, pd, pl = results.get(k, (0, 0, 0))
                results[k] = (pw + w, pd + d, pl + lo)
            self.pool.assign(done)
        self.decisions += int(buf.learn.sum())
        _, _, last_value = self.policy.act(obs.reshape(2 * E, -1))
        return obs, last_value, totals, rounds, results, reward_sum

    def run(self) -> None:
        a = self.a
        self.t0 = time.time()
        last_ckpt = self.t0
        budget = a.minutes * 60
        obs = self.env.observe()
        log = open(self.dir / "log.jsonl", "a")
        print(f"[train] {a.run}: {a.envs} matches, {O.SIZE} inputs, budget {a.minutes} min", flush=True)
        while time.time() - self.t0 < budget:
            t_roll = time.time()
            ticks_before = self.env.clock
            obs, last_value, totals, rounds, results, reward_sum = self.rollout(obs)
            roll_s = time.time() - t_roll
            frac = min(1.0, (time.time() - self.t0) / budget)
            stats = ppo.update(self.policy, self.opt, self.buf, last_value, self.s, frac)
            self.update_n += 1
            self.fade()
            if self.update_n % a.snapshot_every == 0:
                self.pool.add_snapshot(self.policy, self.update_n)
            row = {
                "update": self.update_n, "minutes": round(self.minutes_before + (time.time() - self.t0) / 60, 2),
                "decisions": self.decisions, "ticks_per_s": round((self.env.clock - ticks_before) * a.envs / roll_s),
                "stage": self.stage, "shaping": round(self.env.shaping, 3),
                "reward_per_decision": reward_sum / max(1, int(self.buf.learn.sum())), **rounds, **totals,
                "win_rate": {self.pool.name(k): round(v, 3) for k, v in self.pool.score.items()},
                "results": {self.pool.name(k): v for k, v in results.items()},
                "near_overflow": int(self.env.m.near_overflow.sum()), "snapshots": len(self.pool.snapshots), **stats,
            }
            log.write(json.dumps(row) + "\n")
            log.flush()
            wr = " ".join(f"{k}={v:.2f}" for k, v in row["win_rate"].items() if not k.startswith("snap"))
            print(
                f"[train] u{self.update_n} {row['minutes']:.1f}m {row['ticks_per_s']:,} t/s rounds {rounds['rounds']} "
                f"scored {rounds['scored']} hits {totals['hits']:.0f} builds {totals['builds']:.0f} "
                f"ent {stats['entropy']:.2f} stage {self.stage} | {wr}",
                flush=True,
            )
            row_temp = gpu_temp()
            if row_temp is not None and self.update_n % 20 == 0:
                print(f"[train] GPU {row_temp} C", flush=True)
            cool_down(a.max_gpu_temp)
            if time.time() - last_ckpt > a.checkpoint_minutes * 60:
                self.save()
                last_ckpt = time.time()
        self.save()
        print("[train] done", flush=True)


def main() -> None:
    Trainer(parse()).run()


if __name__ == "__main__":
    main()
