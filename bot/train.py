"""Trains the bot by self-play.

    python -u -m bot.train --run night1 --hours 7        # goes on from its last save if there is one

Everything it needs to go on is saved every few minutes in runs/bot/<run>/."""

import argparse
import copy
import json
import math
import shutil
import time
from pathlib import Path

import numpy as np
import torch

from . import net as N
from .check import NAMES
from .env import BotEnv, build
from .heat import Heat
from .names import names

ROOT = Path(__file__).resolve().parent.parent / "runs" / "bot"
D = torch.device("cuda")
SCRIPTS = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 13]  # gate and lane are never trained against: the exam
SELF, SCRIPT, TURNS = -1, -2, -3  # TURNS: the turn-based bot at the keys
SLOTS = 3  # old copies playing at once
HEADS = ["move", "jump", "capture", "use", "yaw", "pitch"]
FLOORS = [0.25, 0.15, 0.03, 0.10, 0.20, 0.25]  # least share of randomness a head keeps (halved late)
OBS = ("vec", "near", "far", "mask")


def lerp(a, b, t):
    return a + (b - a) * min(max(t, 0.0), 1.0)


def half(state: dict) -> dict:
    return {k: v.detach().to("cpu", torch.float16 if v.is_floating_point() else v.dtype) for k, v in state.items()}


class Trainer:
    def __init__(self, a):
        self.a = a
        self.dir = ROOT / a.run
        (self.dir / "pool").mkdir(parents=True, exist_ok=True)
        torch.backends.cuda.matmul.allow_tf32 = True
        torch.manual_seed(a.seed)
        self.rng = np.random.default_rng(a.seed)
        self.heat = Heat()
        self.dll = self.dir / "irr_bot.dll"  # its own copy: changing the sim doesn't touch a night that runs
        if not self.dll.exists():
            shutil.copy(build(), self.dll)
        self.env = BotEnv(a.envs, lib_path=self.dll, threads=self.heat.threads, bank=2048, seed=a.seed + int(time.time()) % 100000)
        self.size = self.env.size
        self.actor, self.critic = N.Actor(self.size).to(D), N.Critic(self.size, 640).to(D)
        self.ema = copy.deepcopy(self.actor).requires_grad_(False)
        self.optim()
        self.main = None  # the main bot's things while an exploiter trains
        self.slots = [copy.deepcopy(self.actor).requires_grad_(False) for _ in range(SLOTS)]
        self.slot_id = [-1] * SLOTS
        self.pool = []  # {name, wins, games, exploiter}
        self.s = {"elapsed": 0.0, "round": 0, "choices": 0, "coef": [0.01] * 6, "exploits": 0, "best": -1.0, "lr_scale": 1.0,
                  "bad": 0, "pool_at": 0.0, "swap_at": -1e9, "gauntlet_at": 0.0, "phase_at": 0.0}
        self.script_wr = {s: 0.5 for s in range(1, 14)}
        self.exploit_wr = [0.0, 0]
        if (self.dir / "last.pt").exists():
            self.load()
        elif a.begin:
            self.begin(Path(a.begin))
        self.teacher = None
        if a.copy or a.advice or a.facing:
            from .teacher import Teacher
            self.teacher = Teacher(self.env)
        self.layout()

    def optim(self):
        self.opt = torch.optim.Adam([*self.actor.parameters(), *self.critic.parameters()], lr=2.5e-4, eps=1e-5, fused=True)

    # --- saving -----------------------------------------------------------------------------

    def state(self) -> dict:
        return {"actor": self.actor.state_dict(), "critic": self.critic.state_dict(), "ema": self.ema.state_dict(),
                "opt": self.opt.state_dict()}

    def put(self, d: dict):
        self.actor.load_state_dict(d["actor"])
        self.critic.load_state_dict(d["critic"])
        self.ema.load_state_dict(d["ema"])
        self.opt.load_state_dict(d["opt"])

    def write(self, obj, path: Path):
        tmp = path.with_suffix(".tmp")
        torch.save(obj, tmp)
        for i in range(10):  # a virus scanner may hold the old file for a moment
            try:
                tmp.replace(path)
                return
            except PermissionError:
                time.sleep(0.5)

    def save(self, name="last.pt"):
        self.write({"now": self.state(), "main": self.main, "s": self.s, "pool": self.pool, "size": self.size,
                    "script_wr": self.script_wr, "exploit_wr": self.exploit_wr}, self.dir / name)
        if name == "last.pt" and self.s["elapsed"]:  # bot.cmd plays the newest brain there is
            self.write({"actor": half(self.ema.state_dict()), "size": self.size, "hour": self.s["elapsed"] / 3600, "run": self.a.run}, self.dir.parent / "latest.pt")

    def load(self):
        for name in ("last.pt", "before.pt"):
            try:
                d = torch.load(self.dir / name, map_location=D, weights_only=False)
                break
            except Exception as e:  # cut off while writing
                print(name, "can't be read:", e, flush=True)
        self.put(d["now"])
        self.main, self.pool, self.script_wr, self.exploit_wr = d["main"], d["pool"], d["script_wr"], d["exploit_wr"]
        self.s.update(d["s"])
        print(f"going on from {self.s['elapsed'] / 3600:.2f} h, round {self.s['round']}", flush=True)

    def begin(self, path: Path):
        """Goes on from another run's bot. Numbers it didn't see yet, or that mean something else
        now, count for nothing until it learns them."""
        d = torch.load(path, map_location=D, weights_only=False)
        self.actor.load_state_dict(d["now"]["ema"])
        self.critic.load_state_dict(d["now"]["critic"])
        new = [] if self.a.same else [i for i, (group, name) in enumerate(names()) if group == "teleporting" or name == "a bat hit teleports now"]
        new += list(range(self.env.vec_used, self.size["VEC"]))
        with torch.no_grad():
            self.actor.eyes.vec.weight[:, new] = 0
            for side in (0, self.size["VEC"]):
                self.critic.eyes.vec.weight[:, [side + i for i in new]] = 0
        self.ema.load_state_dict(self.actor.state_dict())
        self.optim()
        self.to_pool()
        for other in self.a.also:  # more brains to play against
            w = torch.load(other, map_location=D, weights_only=False)["actor"]
            keep = copy.deepcopy(self.ema.state_dict())
            self.ema.load_state_dict({k: v.float() for k, v in w.items()})
            self.to_pool()
            self.ema.load_state_dict(keep)
        self.s["schooled"] = True
        print(f"begins from {path}", flush=True)

    # --- who plays whom ---------------------------------------------------------------------

    def layout(self):
        """Matches in order: against itself, each old copy, scripts. An exploiter only meets the main bot."""
        E = self.env.E
        self.kind = np.full(E, SELF)
        if self.main is not None:
            self.slots[0].load_state_dict(self.main["ema"])
            self.kind[:] = 0
        elif self.a.solo:
            pass
        else:
            old = int(E * 0.05) if self.pool else 0
            script = int(E * lerp(0.25, 0.10, self.frac() / 0.4))
            for k in range(SLOTS):
                self.kind[E - script - (k + 1) * old : E - script - k * old] = k
            self.kind[E - script :] = SCRIPT
            if self.a.facing:  # fewer once it is beaten
                share = self.a.facing * (1.0 if self.s.get("turns_wr", 0.5) < 0.8 else 0.4)
                end = E - script - SLOTS * old
                self.kind[end - int(E * share) : end] = TURNS
        self.env.style[:] = 0
        self.scripted = np.nonzero(self.kind == SCRIPT)[0]
        self.deal(self.scripted)
        both = np.zeros((E, 2), bool)
        both[:, 0] = True
        both[:, 1] = self.kind == SELF
        self.mine = torch.from_numpy(np.nonzero(both.reshape(-1))[0]).to(D)
        self.theirs = [torch.from_numpy(np.nonzero(self.kind == k)[0] * 2 + 1).to(D) for k in range(SLOTS)]
        self.turns = torch.from_numpy(np.nonzero(self.kind == TURNS)[0] * 2 + 1).to(D)
        self.practice()
        self.env.reset()
        self.h = torch.zeros(1, len(self.mine), N.MEMORY, device=D)
        self.hc = torch.zeros(1, len(self.mine), N.MEMORY, device=D)
        self.ho = [torch.zeros(1, len(t), N.MEMORY, device=D) for t in self.theirs]
        self.first = torch.ones(E * 2, dtype=torch.bool, device=D)

    def deal(self, envs):
        """Scripts the bot does worst against come up most."""
        if len(envs):
            w = np.array([1.05 - self.script_wr[s] for s in SCRIPTS])
            self.env.style[envs] = self.rng.choice(SCRIPTS, len(envs), p=w / w.sum())

    def frac(self) -> float:
        """How far along: the steps, the randomness and the hints shrink with it."""
        return self.a.along + (1 - self.a.along) * self.s["elapsed"] / (self.a.hours * 3600)

    def practice(self):
        f = self.frac()
        self.env.settings(practice=lerp(0.8, 0.3, f / 0.6), near_home=lerp(0.6, 0.2, f / 0.4), gamma=self.a.gamma)

    def swap_slots(self):
        if not self.pool or self.main is not None:
            return
        w = np.array([(1.0 - (p["wins"] + 1) / (p["games"] + 2)) ** 2 + 0.02 for p in self.pool])
        w[-3:] += w.mean()
        for k in range(SLOTS):
            i = int(self.rng.choice(len(self.pool), p=w / w.sum()))
            self.slots[k].load_state_dict(torch.load(self.dir / "pool" / self.pool[i]["name"], map_location=D))
            self.slot_id[k] = i
            self.ho[k].zero_()

    def to_pool(self, exploiter=False):
        name = f"{'x' if exploiter else 'm'}{len(self.pool):03d}.pt"
        self.write(half(self.ema.state_dict()), self.dir / "pool" / name)
        self.pool.append({"name": name, "wins": 0.0, "games": 0.0, "exploiter": exploiter, "hour": self.s["elapsed"] / 3600})

    # --- playing ----------------------------------------------------------------------------

    def see(self):
        o = self.env.obs
        out = {}
        for k in OBS:
            t = torch.from_numpy(o[k]).to(D)
            out[k] = t.view(-1, t.shape[-1])
        out["aux"] = torch.from_numpy(o["aux"]).to(D).view(-1, self.size["AUX"])
        return out

    @torch.no_grad()
    def rollout(self):
        T, E, M = self.a.steps, self.env.E, len(self.mine)
        sz = self.size
        b = {"vec": torch.empty(T, M, sz["VEC"], device=D, dtype=torch.float16),
             "other": torch.empty(T, M, sz["VEC"], device=D, dtype=torch.float16),
             "near": torch.empty(T, M, sz["GRID"], device=D, dtype=torch.uint8), "far": torch.empty(T, M, sz["FAR"], device=D, dtype=torch.uint8),
             "mask": torch.empty(T, M, sz["MASK"], device=D, dtype=torch.uint8), "aux": torch.empty(T, M, sz["AUX"], device=D, dtype=torch.uint8),
             "act": torch.empty(T, M, 6, device=D, dtype=torch.uint8), "logp": torch.empty(T, M, device=D),
             "first": torch.empty(T, M, device=D, dtype=torch.bool), "rew": torch.empty(T, M, device=D), "done": torch.empty(T, M, device=D, dtype=torch.uint8)}
        b["h"] = self.h.clone()
        f = self.frac()
        shape = 0.3 if self.main is not None else lerp(self.a.hint, 0.0, (f - 0.1) / 0.45)
        weights = torch.tensor([1.0, 0.25, shape], device=D)
        stats = {"used": np.zeros(sz["USES"]), "ends": np.zeros(5), "length": [], "caps": 0.0}
        other = self.mine ^ 1
        ask = self.advice() > 0
        who = self.mine[torch.randperm(M, device=D)[: M // 4]] if ask else None  # asking it takes longer than playing
        if ask:
            b["said"], b["valid"] = torch.empty(T, M, 6, device=D, dtype=torch.uint8), torch.empty(T, M, device=D, dtype=torch.bool)
        for t in range(T):
            o = self.see()
            if ask:
                said, valid = self.say(o["mask"], who)
                b["said"][t], b["valid"][t] = said[self.mine].byte(), valid[self.mine]
            act = torch.zeros(E * 2, 6, dtype=torch.int64, device=D)
            with torch.autocast("cuda", torch.bfloat16):
                h = self.h * (~self.first[self.mine]).float()[None, :, None]
                y, h = self.actor.step(*(o[k][self.mine] for k in OBS[:3]), h)
                mine, logp = self.actor.act(y.float(), o["mask"][self.mine])
                self.h = h.float()
                act[self.mine] = mine
                for k, them in enumerate(self.theirs):
                    if len(them):
                        h = self.ho[k] * (~self.first[them]).float()[None, :, None]
                        y, h = self.slots[k].step(*(o[n][them] for n in OBS[:3]), h)
                        act[them] = self.slots[k].act(y.float(), o["mask"][them])[0]
                        self.ho[k] = h.float()
            if len(self.turns):
                act[self.turns] = self.say(o["mask"], self.turns)[0][self.turns]
            for k in ("vec", "near", "far", "mask", "aux"):
                b[k][t] = o[k][self.mine].to(b[k].dtype)
            b["other"][t] = o["vec"][other].half()
            b["act"][t], b["logp"][t], b["first"][t] = mine.byte(), logp, self.first[self.mine]
            self.env.step(act.view(E, 2, 6).int().cpu().numpy())
            rew = torch.from_numpy(self.env.rew).to(D).view(-1, 3)
            b["rew"][t] = (rew[self.mine] * weights).sum(-1)
            done = torch.from_numpy(self.env.done).to(D).repeat_interleave(2)
            b["done"][t] = done[self.mine]
            self.first = done > 0
            self.count(stats)
        o = self.see()
        # Values, then advantages.
        val = torch.empty(T, M, device=D)
        last = torch.empty(M, device=D)
        hc = torch.empty_like(self.hc)
        b["hc"] = self.hc.clone()
        with torch.autocast("cuda", torch.bfloat16):
            for i in range(0, M, 2048):
                s = slice(i, i + 2048)
                v, h = self.critic.carry(b["vec"][:, s].float(), b["other"][:, s].float(), b["near"][:, s], b["far"][:, s], self.hc[:, s], b["first"][:, s])
                val[:, s], hc[:, s] = v, h.float()
                w = self.mine[s]
                v, _ = self.critic.carry(o["vec"][w][None], o["vec"][other[s]][None], o["near"][w][None], o["far"][w][None], hc[:, s], self.first[w][None])
                last[s] = v[0]
        self.hc = hc
        g, lam = self.a.gamma, 0.95
        adv, run, nxt = torch.empty_like(val), torch.zeros(M, device=D), last
        for t in reversed(range(T)):
            over, cut = b["done"][t] > 0, b["done"][t] == 4  # out of practice time: worth what it was worth
            ahead = torch.where(cut, val[t], torch.where(over, 0.0, nxt))
            delta = b["rew"][t] + g * ahead - val[t]
            run = delta + g * lam * run * (~over)
            adv[t], nxt = run, val[t]
        b["adv"], b["ret"], b["val"] = adv, adv + val, val
        self.s["choices"] += T * M
        return b, stats

    def count(self, stats):
        e = self.env
        stats["used"] += np.bincount(e.did[:, 0], minlength=self.size["USES"])
        stats["caps"] += np.abs(e.rew[:, 0, 1]).sum()
        ended = np.nonzero(e.done)[0]
        if not len(ended):
            return
        stats["ends"] += np.bincount(e.done[ended], minlength=5)
        full = ended[e.info[ended, 0] == 0]
        stats["length"] += e.info[full, 1].tolist()
        won = np.select([e.done == 1, e.done == 2], [1.0, 0.0], 0.5)
        for i in ended[(e.done[ended] < 4)]:
            k = self.kind[i]
            if self.main is not None:
                self.exploit_wr[0] += 0.004 * (won[i] - self.exploit_wr[0])
                self.exploit_wr[1] += 1
            elif k >= 0 and self.slot_id[k] >= 0:
                p = self.pool[self.slot_id[k]]
                p["wins"], p["games"] = p["wins"] * 0.995 + won[i], p["games"] * 0.995 + 1
            elif k == TURNS:
                self.s["turns_wr"] = self.s.get("turns_wr", 0.5) * 0.995 + 0.005 * won[i]
            elif k == SCRIPT:
                s = int(e.style[i])
                self.script_wr[s] += 0.02 * (won[i] - self.script_wr[s])
        self.deal(ended[self.kind[ended] == SCRIPT])

    # --- the turn-based bot's advice ------------------------------------------------------------

    def advice(self) -> float:
        """How much copying the turn-based bot still counts next to winning: less and less, then nothing."""
        return 0.0 if self.main is not None else self.a.advice * max(0.0, 1 - self.frac() / self.a.advice_until)

    def say(self, mask, who, cold=0.15):
        """What the turn-based bot would press for the players `who` now, and where it has something to say."""
        move = torch.full((len(mask),), -1, dtype=torch.int32, device=D)
        move[who] = self.teacher.moves(self.teacher.see()[who], cold)
        keys, ok = self.teacher.keys(move)
        said = torch.from_numpy(keys).to(D).view(-1, 6).long()
        return said, torch.from_numpy(ok).to(D).view(-1).bool() & (mask.gather(1, said[:, 3:4])[:, 0] > 0)

    def copying(self, minutes: float):
        """Learns only to do what the turn-based bot would, in fights too: a self-taught bot's own fighting is mostly random
        presses, and copying those as well drowned the rest. Part of the players are played by it (where it has nothing to
        say, in a fall, by the brain it began from), the others by the learner itself, so it also hears what to do in the places its own mistakes lead to."""
        hands = N.Actor(self.size).to(D).eval()
        hands.load_state_dict(self.actor.state_dict())
        e, T = self.env, self.a.steps
        e.settings(practice=0.5, near_home=0.3, from_bank=0.2, delays=0.0, match_steps=5400)
        e.style[:] = 0
        e.reset()
        opt = torch.optim.Adam(self.actor.parameters(), lr=4e-4, eps=1e-5, fused=True)
        n, t0, turn = e.E * 2, time.time(), 0
        h, first = torch.zeros(1, n, N.MEMORY, device=D), torch.ones(n, dtype=torch.bool, device=D)
        hh = h.clone()
        shown = {"loss": 0.0, "same": 0.0, "n": 0}
        while time.time() - t0 < minutes * 60:
            self.heat.wait()
            e.threads(self.heat.threads)
            part = (time.time() - t0) / (minutes * 60)
            for g in opt.param_groups:
                g["lr"] = 4e-4 * (1 - 0.8 * part)
            pick = torch.randperm(n, device=D)[:6144]
            led = torch.zeros(n, dtype=torch.bool, device=D)
            led[pick] = torch.from_numpy(self.rng.random(len(pick)) < 0.6 - 0.5 * part).to(D)  # by the turn-based bot, for this stretch
            rows = {k: [] for k in (*OBS, "said", "valid", "first")}
            h0 = h[:, pick].clone()
            for _ in range(T):
                o = self.see()
                said, valid = self.say(o["mask"], pick)
                with torch.no_grad(), torch.autocast("cuda", torch.bfloat16):
                    y, h = self.actor.step(*(o[k] for k in OBS[:3]), h.float() * (~first).float()[None, :, None])
                    act = self.actor.act(y.float(), o["mask"])[0]
                    y, hh = hands.step(*(o[k] for k in OBS[:3]), hh.float() * (~first).float()[None, :, None])
                    theirs = hands.act(y.float(), o["mask"])[0]
                h = h.float()
                for k in OBS:
                    rows[k].append(o[k][pick])
                rows["said"].append(said[pick]), rows["valid"].append(valid[pick]), rows["first"].append(first[pick])
                act = torch.where(led[:, None], torch.where(valid[:, None], said, theirs.long()), act)
                e.step(act.view(e.E, 2, 6).int().cpu().numpy())
                first = torch.from_numpy(e.done).to(D).repeat_interleave(2) > 0
            x = {k: torch.stack(v) for k, v in rows.items()}
            for c in torch.cat([torch.randperm(len(pick), device=D) for _ in range(2)]).split(512):
                with torch.autocast("cuda", torch.bfloat16):
                    y = self.actor.think(x["vec"][:, c], x["near"][:, c], x["far"][:, c], h0[:, c], x["first"][:, c])
                    logp, ent, _ = self.actor.judge(y, x["mask"][:, c], x["said"][:, c].int())
                v = x["valid"][:, c]
                loss = -(logp * v).sum() / v.sum().clamp(min=1)
                opt.zero_grad(set_to_none=True)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(self.actor.parameters(), 1.0)
                opt.step()
                shown["loss"] += loss.item()
                shown["n"] += 1
            turn += 1
            if turn % 10 == 0:
                print(f"copying {time.time() - t0:.0f}s loss {shown['loss'] / shown['n']:.2f} ent {[round(v, 2) for v in ent.tolist()]} cpu {self.heat.now.get('CPU temperature')}", flush=True)
                shown["loss"], shown["n"] = 0.0, 0
            if turn % 30 == 0:
                self.write({"actor": half(self.actor.state_dict()), "size": self.size}, self.dir / "copying.pt")
        self.ema.load_state_dict(self.actor.state_dict())
        self.optim()
        self.to_pool()
        self.s["copied"] = True
        self.write({"actor": half(self.actor.state_dict()), "size": self.size}, self.dir / "copied.pt")
        self.layout()
        self.save()

    # --- the first minutes: copying the scripts ------------------------------------------------

    def school(self, minutes: float):
        """A mix of every script's ideas to begin from, so that the first hours of self-play are
        spent on playing well and not on finding out how to cross the void."""
        e, T = self.env, self.a.steps
        good = np.array([2, 2, 4, 4, 5, 6, 7, 7, 8, 9, 10, 10, 3], np.int32)
        e.settings(practice=0.6, near_home=0.4, from_bank=0.0, delays=0.0, match_steps=5400)
        e.teach(self.rng.choice(good, (e.E, 2)).astype(np.int32), slips=0.12)
        e.reset()
        opt = torch.optim.Adam(self.actor.parameters(), lr=1e-3, eps=1e-5, fused=True)
        N_ = e.E * 2
        h, first = torch.zeros(1, N_, N.MEMORY, device=D), torch.ones(N_, dtype=torch.bool, device=D)
        nobody = np.zeros((e.E, 2, 6), np.int32)
        t0, turn, uses = time.time(), 0, self.size["USES"]
        while time.time() - t0 < minutes * 60:
            self.heat.wait()
            e.threads(self.heat.threads)
            lr = 1e-3 * (1 - 0.8 * (time.time() - t0) / (minutes * 60))
            for g in opt.param_groups:
                g["lr"] = lr
            pick = torch.randperm(N_, device=D)[:3072]
            rows = {k: [] for k in ("vec", "near", "far", "mask", "act", "first")}
            for _ in range(T):
                o = self.see()
                for k in OBS:
                    rows[k].append(o[k][pick])
                rows["first"].append(first[pick])
                e.step(nobody)
                rows["act"].append(torch.from_numpy(e.lesson()).to(D).view(-1, 6)[pick])
                first = torch.from_numpy(e.done).to(D).repeat_interleave(2) > 0
            x = {k: torch.stack(v) for k, v in rows.items()}
            act, mask = x["act"].long(), x["mask"]
            act[..., 3] *= mask[..., :uses].gather(-1, act[..., 3:4]).squeeze(-1) > 0  # couldn't be done anyway
            act[..., 2] *= mask[..., uses] > 0
            # The memory starts empty: a script's choices hang on what is in sight.
            total = 0.0
            for c in torch.arange(len(pick), device=D).split(768):
                with torch.autocast("cuda", torch.bfloat16):
                    y = self.actor.think(x["vec"][:, c], x["near"][:, c], x["far"][:, c], h[:, c], x["first"][:, c])
                    logp, ent, _ = self.actor.judge(y, mask[:, c], act[:, c].int())
                loss = -logp.mean() - 0.4 * ent.sum()  # not too sure of itself: it has more to find out
                opt.zero_grad(set_to_none=True)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(self.actor.parameters(), 1.0)
                opt.step()
                total += loss.item()
            turn += 1
            if turn % 40 == 0:
                print(f"school {time.time() - t0:.0f}s loss {total / 4:.2f} ent {[round(v, 2) for v in ent.tolist()]}", flush=True)
        e.teach(None)
        self.ema.load_state_dict(self.actor.state_dict())
        self.optim()
        self.to_pool()
        self.s["schooled"] = True
        self.layout()
        self.save()

    # --- learning ---------------------------------------------------------------------------

    def learn(self, b) -> dict:
        f = self.frac()
        T, M = b["logp"].shape
        lr = lerp(math.log(self.a.lr), math.log(4e-5), f) if self.main is None else math.log(1.5e-4)
        for g in self.opt.param_groups:
            g["lr"] = math.exp(lr) * self.s["lr_scale"] * min(1.0, (self.s["round"] + 1) / 20)
        coef = torch.tensor(self.s["coef"], device=D)
        keep = lerp(0.004, 0.0004, f)  # a tool it once found useless stays tried now and then: it may pay off once it plays better
        said, warm = self.advice() if "said" in b else 0.0, self.s["round"] < self.a.warm  # first only the judge learns what this way of playing leads to
        adv = b["adv"]
        adv = (adv - adv.mean()) / (adv.std() + 1e-5)
        size = max(self.a.batch // T, 1)
        sums, n, stop = {}, 0, False
        for _ in range(self.a.passes):
            order = torch.randperm(M, device=D)
            for i in range(0, M - size + 1, size):
                c = order[i : i + size]
                x = {k: b[k][:, c] for k in ("vec", "other", "near", "far", "mask", "aux", "act", "logp", "first", "ret")}
                vec, act = x["vec"].float(), x["act"].int()
                with torch.autocast("cuda", torch.bfloat16):
                    y = self.actor.think(vec, x["near"], x["far"], b["h"][:, c], x["first"])
                    logp, ent, forgot = self.actor.judge(y, x["mask"], act)
                    guess = self.actor.guess(y).float()
                    v = self.critic(vec, x["other"].float(), x["near"], x["far"], b["hc"][:, c], x["first"])
                ratio = (logp - x["logp"]).exp()
                a = adv[:, c]
                pi = -torch.min(ratio * a, ratio.clamp(0.8, 1.2) * a).mean()
                value = self.critic.loss(v, x["ret"]).mean()
                aux = x["aux"].long()
                where = sum(torch.nn.functional.cross_entropy(g.flatten(0, 1), aux[..., j].flatten())
                            for j, g in enumerate(guess.split([32, 24, 7], -1)))
                loss = pi + 0.5 * value - (coef * ent).sum() + 0.03 * where + keep * forgot
                if said:
                    v = b["valid"][:, c]
                    told = -(self.actor.judge(y, x["mask"], b["said"][:, c].int())[0] * v).sum() / v.sum().clamp(min=1)
                    loss = loss + said * told
                    sums["told"] = sums.get("told", 0) + told.detach()
                if warm:
                    loss = 0.5 * value
                self.opt.zero_grad(set_to_none=True)
                loss.backward()
                norm = torch.nn.utils.clip_grad_norm_(self.actor.parameters(), 0.5)
                norm2 = torch.nn.utils.clip_grad_norm_(self.critic.parameters(), 1.0)
                with torch.no_grad():
                    norm = torch.nan_to_num(norm) if warm else norm
                    kl = ((ratio - 1) - (logp - x["logp"])).mean()
                    ok = torch.isfinite(loss) & torch.isfinite(norm) & torch.isfinite(norm2)
                if not bool(ok):
                    self.s["bad"] += 1
                    if self.s["bad"] >= 3:
                        raise RuntimeError("the numbers broke three times")
                    continue
                self.opt.step()
                n += 1
                for k, z in (("pi", pi), ("value", value), ("where", where), ("forgot", forgot), ("kl", kl), ("ent", ent), ("norm", norm)):
                    sums[k] = sums.get(k, 0) + z.detach()
                if float(kl) > 0.04:
                    stop = True
                    break
            if stop:
                break
        out = {k: (v / max(n, 1)).tolist() for k, v in sums.items()}
        self.s["bad"] = 0 if n else self.s["bad"]
        decay = 0.99 if self.s["round"] < 500 else 0.995
        with torch.no_grad():
            for p, q in zip(self.ema.parameters(), self.actor.parameters()):
                p.lerp_(q, 1 - decay)
        base = lerp(math.log(0.012), math.log(0.0012), f / 0.9)
        base = math.exp(base) if self.main is None else 0.006
        for i, e in enumerate(out.get("ent", [])):  # a head about to die out gets more randomness
            low = FLOORS[i] * lerp(1.0, 0.5, (f - 0.5) / 0.4)
            c = self.s["coef"][i]
            self.s["coef"][i] = min(c * 1.05, 0.08) if e < low else max(c * 0.95, base)
        var = 1 - ((b["ret"] - b["val"]).var() / (b["ret"].var() + 1e-6)).item()
        out |= {"steps": n, "explained": var}
        return out

    # --- the test: the averaged bot against every script, whole matches ----------------------

    @torch.no_grad()
    def gauntlet(self, each=16, limit=2700) -> dict:
        torch.cuda.empty_cache()
        styles = list(range(1, 14))
        e = BotEnv(each * len(styles), lib_path=self.dll, threads=self.heat.threads, bank=0, seed=7 + self.s["round"])
        e.style[:] = np.repeat(styles, each)
        for steps in (2, limit):  # begins at 0 and ends together
            e.settings(practice=0.0, delays=0.0, from_bank=0.0, match_steps=steps)
            if steps == 2:
                e.reset()
        for _ in range(2):  # everyone starts anew
            e.step(np.zeros((e.E, 2, 6), np.int32))
        h = torch.zeros(1, e.E, N.MEMORY, device=D)
        result, open_ = np.full(e.E, 0.5), np.ones(e.E, bool)
        for t in range(limit):
            if t % 200 == 0:
                self.heat.wait()
            o = {k: torch.from_numpy(e.obs[k][:, 0]).to(D) for k in OBS}
            with torch.autocast("cuda", torch.bfloat16):
                y, h = self.ema.step(o["vec"], o["near"], o["far"], h.float())
                a, _ = self.ema.act(y.float(), o["mask"])
            act = np.zeros((e.E, 2, 6), np.int32)
            act[:, 0] = a.cpu().numpy()
            e.step(act)
            over = open_ & (e.done > 0)
            result[over] = np.select([e.done[over] == 1, e.done[over] == 2], [1.0, 0.0], 0.5)
            open_ &= e.done == 0
            if not open_.any():
                break
        wr = result.reshape(len(styles), each).mean(1)
        return {NAMES[s]: round(float(w), 3) for s, w in zip(styles, wr)}

    def test(self):
        r = self.gauntlet()
        mean, worst = float(np.mean(list(r.values()))), min(r.values())
        score = 0.5 * mean + 0.5 * worst
        self.log({"kind": "gauntlet", "hour": self.s["elapsed"] / 3600, "mean": mean, "worst": worst, "wins": r})
        print("GAUNTLET", f"mean {mean:.2f} worst {worst:.2f}", r, flush=True)
        if score >= self.s["best"] - 0.01:
            self.s["best"], self.s["drops"] = max(score, self.s["best"]), 0
            self.save("best.pt")
        elif score < self.s["best"] - 0.15:
            self.s["drops"] = self.s.get("drops", 0) + 1
            if self.s["drops"] >= 3 and (self.dir / "best.pt").exists():
                print("back to the best one, with smaller steps", flush=True)
                self.put(torch.load(self.dir / "best.pt", map_location=D, weights_only=False)["now"])
                self.s["lr_scale"] *= 0.5
                self.s["drops"] = 0

    def log(self, row: dict):
        with open(self.dir / "log.jsonl", "a") as f:
            f.write(json.dumps(row) + "\n")

    # --- the night --------------------------------------------------------------------------

    def exploiter(self):
        """Starts or ends an exploiter: a copy that only learns to beat the main bot of now."""
        f, when = self.frac(), [0.50, 0.62, 0.74]
        if self.main is None:
            if self.s["exploits"] < min(len(when), self.a.rivals) and f >= when[self.s["exploits"]] and not self.a.solo:
                self.main = {k: copy.deepcopy(v) for k, v in self.state().items()}
                self.exploit_wr, self.s["phase_at"] = [0.5, 0], self.s["elapsed"]
                self.actor.load_state_dict(self.main["ema"])
                self.optim()
                self.s["coef"] = [0.006] * 6
                print("an exploiter starts", flush=True)
                self.layout()
            return
        spent = (self.s["elapsed"] - self.s["phase_at"]) / (self.a.hours * 3600)
        if spent > 0.055 or (self.exploit_wr[0] > 0.72 and self.exploit_wr[1] > 1500):
            print(f"the exploiter ends at {self.exploit_wr[0]:.2f} of its games", flush=True)
            self.log({"kind": "exploiter", "hour": self.s["elapsed"] / 3600, "wins": self.exploit_wr[0], "share": spent})
            self.to_pool(exploiter=True)
            self.optim()
            self.put(self.main)
            self.main = None
            self.s["exploits"] += 1
            self.layout()
            self.swap_slots()

    def run(self):
        print(json.dumps(vars(self.a)), "numbers seen", self.env.vec_used, flush=True)
        if self.a.school and not self.s.get("schooled") and self.s["round"] == 0:
            self.school(self.a.school)
            self.test()
        if self.a.copy and not self.s.get("copied") and self.s["round"] == 0:
            self.copying(self.a.copy)
        if self.a.begin and self.s["round"] == 0:
            self.test()
            self.s["best"] = -1.0
        saved = shown = time.time()
        relayout = self.s["elapsed"]
        used, ends, caps, lengths = np.zeros(self.size["USES"]), np.zeros(5), 0.0, []
        began = self.s["choices"]
        while self.s["elapsed"] < self.a.hours * 3600:
            self.heat.wait()
            t0 = time.time()
            self.env.threads(self.heat.threads)
            b, st = self.rollout()
            t1 = time.time()
            out = self.learn(b)
            del b
            t2 = time.time()
            s = self.s
            s["round"] += 1
            s["elapsed"] += t2 - t0
            used, ends, caps = used + st["used"], ends + st["ends"], caps + st["caps"]
            lengths += st["length"]
            if s["elapsed"] - s["pool_at"] > self.a.hours * 3600 / 60 and self.main is None:
                s["pool_at"] = s["elapsed"]
                self.to_pool()
            if s["elapsed"] - s["swap_at"] > 120:
                s["swap_at"] = s["elapsed"]
                self.practice()
                if self.main is None and self.pool and not (self.kind == 0).any() and not self.a.solo:
                    self.layout()  # the first old copies
                elif self.main is None and s["elapsed"] - relayout > 1200:
                    relayout = s["elapsed"]
                    self.layout()
                self.swap_slots()
            self.exploiter()
            if time.time() - shown > self.a.show:
                row = {"kind": "round", "hour": round(s["elapsed"] / 3600, 3), "round": s["round"], "choices": s["choices"],
                       "rate": round((s["choices"] - began) / (time.time() - shown)), "play": round(t1 - t0, 2), "learn": round(t2 - t1, 2),
                       "exploiter": self.main is not None, "exploit_wr": round(self.exploit_wr[0], 3), "cpu": self.heat.now.get("CPU temperature"),
                       "peak": self.heat.peak, "gpu": self.heat.now.get("GPU temperature"), "threads": self.heat.threads, "caps": float(caps),
                       "ends": ends.tolist(), "length_s": round(float(np.mean(lengths)) / 15, 1) if lengths else None,
                       "used": {k: round(float(v), 5) for k, v in zip(USE_NAMES, used / max(used.sum(), 1))},
                       "scripts": {NAMES[k]: round(v, 2) for k, v in self.script_wr.items() if k in SCRIPTS},
                       "turns_wr": round(self.s.get("turns_wr", 0.5), 3),
                       "pool": [round(p["wins"] / max(p["games"], 1), 2) for p in self.pool[-8:]], "coef": [round(c, 5) for c in s["coef"]], **out}
                self.log(row)
                print(f"{row['hour']:.2f}h r{row['round']} {row['rate']:,}/s play {row['play']} learn {row['learn']} kl {out.get('kl', 0):.4f} "
                      f"ev {out['explained']:.2f} ent {[round(e, 2) for e in out.get('ent', [])]} caps {caps:.0f} ends {ends[1:].astype(int).tolist()} "
                      f"len {row['length_s']} cpu {row['cpu']} thr {row['threads']} scripts {' '.join(f'{v:.2f}' for v in row['scripts'].values())}"
                      + (f" TURNS {row['turns_wr']:.2f}" if self.a.facing else "")
                      + (f" EXPLOITER {self.exploit_wr[0]:.2f}" if self.main is not None else ""), flush=True)
                shown, began = time.time(), s["choices"]
                used[:], ends[:], caps, lengths = 0, 0, 0.0, []
            if self.main is None and s["elapsed"] - s["gauntlet_at"] > self.a.test * 60:
                s["gauntlet_at"] = s["elapsed"]
                self.test()
                shown, began = time.time(), s["choices"]
            if time.time() - saved > self.a.save * 60:
                saved = time.time()
                if (self.dir / "last.pt").exists():
                    (self.dir / "last.pt").replace(self.dir / "before.pt")
                self.save()
        self.save()
        self.test()
        self.save("final.pt")
        print("DONE", flush=True)


USE_NAMES = ["none", "light", "heavy", "floor", "ramp", "bat_charge", "smoke_charge", "impulse_charge", "release", "smoke_drop", "cross", "ortho",
             "zone", "lift", "slide", "buy_bat", "buy_slide", "buy_impulse", "buy_smoke", "buy_cross", "buy_ortho", "buy_zone"]


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--run", required=True)
    p.add_argument("--hours", type=float, default=7.0)
    p.add_argument("--envs", type=int, default=6144)
    p.add_argument("--steps", type=int, default=32)
    p.add_argument("--batch", type=int, default=16384)
    p.add_argument("--passes", type=int, default=1)
    p.add_argument("--gamma", type=float, default=0.999)
    p.add_argument("--save", type=float, default=5.0, help="minutes between saves")
    p.add_argument("--test", type=float, default=30.0, help="minutes between tests against every script")
    p.add_argument("--show", type=float, default=30.0, help="seconds between lines")
    p.add_argument("--lr", type=float, default=3e-4, help="step size at the start")
    p.add_argument("--hint", type=float, default=2.0, help="weight of the hints at the start")
    p.add_argument("--school", type=float, default=6.0, help="minutes of copying the scripts at the start")
    p.add_argument("--begin", help="a finished run's final.pt to go on from in a new run, instead of the school")
    p.add_argument("--same", action="store_true", help="the run begun from saw everything this one sees")
    p.add_argument("--along", type=float, default=0.0, help="begin as if this share of the run were over: for a brain that already plays well")
    p.add_argument("--also", nargs="*", default=[], help="more finished brains to play against")
    p.add_argument("--copy", type=float, default=0.0, help="minutes of only copying the turn-based bot, before it learns to win")
    p.add_argument("--facing", type=float, default=0.0, help="share of the matches against the turn-based bot")
    p.add_argument("--advice", type=float, default=0.0, help="how much copying it still counts after that, at first")
    p.add_argument("--advice-until", type=float, default=0.4, help="share of the run after which its advice is gone")
    p.add_argument("--warm", type=int, default=0, help="rounds in which only the judge learns")
    p.add_argument("--rivals", type=int, default=3, help="how many times a copy learns only to beat the bot, 5%% of the run each")
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--solo", action="store_true", help="only against itself")
    Trainer(p.parse_args()).run()


if __name__ == "__main__":
    main()
