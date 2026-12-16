"""PPO for one trainable free-bot agent: a rollout buffer over its rows, GAE
per reward group (one critic each, so a group whose weight fades doesn't
throw the others' value estimates off), and a per-head entropy bonus whose
coefficient rises when that head's entropy falls under its floor.
"""

import math

import torch

ENT_FLOOR = 0.25  # of each head's log(choices)
# The coefficient never decays below its start (a head far above its floor
# early must still be able to react within a few updates once it collapses)
# and climbs fast while a head is under its floor.
ENT_START, ENT_MIN, ENT_MAX, ENT_STEP = 0.005, 0.005, 0.15, 1.3


class Agent:
    def __init__(self, net, rows: torch.Tensor, steps: int, lr: float = 2.5e-4):
        self.net, self.rows, self.T = net, rows, steps
        self.opt = torch.optim.Adam(net.parameters(), lr=lr, eps=1e-5)
        self.ent_coef = torch.full((len(net.head_n),), ENT_START, device=rows.device)
        self.ent_floor = torch.tensor([ENT_FLOOR * math.log(n) for n in net.head_n], device=rows.device)
        self.buf = None

    def _alloc(self, obs: dict) -> None:
        T, R, dev = self.T, self.rows.numel(), self.rows.device
        self.buf = {k: torch.empty((T, R, *v.shape[1:]), dtype=v.dtype, device=dev) for k, v in obs.items()}
        self.act = torch.empty(T, R, len(self.net.head_n), dtype=torch.long, device=dev)
        self.logp = torch.empty(T, R, device=dev)
        self.val = torch.empty(T, R, self.net.value.out_features, device=dev)
        self.rew = torch.empty_like(self.val)
        self.done = torch.empty(T, R, device=dev)

    def sub(self, obs: dict) -> dict:
        return {k: v.index_select(0, self.rows) for k, v in obs.items()}

    def store(self, t: int, obs: dict, actions, logp, value) -> None:
        if self.buf is None:
            self._alloc(obs)
        for k, v in obs.items():
            self.buf[k][t] = v
        self.act[t], self.logp[t], self.val[t] = actions, logp, value

    def reward(self, t: int, rew: torch.Tensor, done: torch.Tensor) -> None:
        self.rew[t] = rew.index_select(0, self.rows)
        self.done[t] = done.index_select(0, self.rows).float()

    def update(self, last_value: torch.Tensor, gamma: float, lam: float = 0.95, epochs: int = 3,
               minibatch: int = 16384, clip: float = 0.2, vcoef: float = 0.5, frac: float = 0.0) -> dict:
        T = self.T
        adv = torch.zeros_like(self.val)
        nxt_adv = torch.zeros_like(last_value)
        nxt_val = last_value
        for t in reversed(range(T)):
            live = (1.0 - self.done[t])[:, None]
            delta = self.rew[t] + gamma * nxt_val * live - self.val[t]
            nxt_adv = delta + gamma * lam * live * nxt_adv
            adv[t] = nxt_adv
            nxt_val = self.val[t]
        ret = (adv + self.val).flatten(0, 1)
        a_all = adv.sum(-1).flatten()
        a_all = (a_all - a_all.mean()) / (a_all.std() + 1e-8)
        obs = {k: v.flatten(0, 1) for k, v in self.buf.items()}
        act, old = self.act.flatten(0, 1), self.logp.flatten()
        for g in self.opt.param_groups:
            g["lr"] = 2.5e-4 * (1.0 - 0.8 * frac)
        n = a_all.numel()
        st = {"pg": 0.0, "vl": 0.0, "kl": 0.0, "clip": 0.0}
        ent_sum = torch.zeros_like(self.ent_coef)
        k = 0
        for _ in range(epochs):
            perm = torch.randperm(n, device=a_all.device)
            for i in range(0, n, minibatch):
                idx = perm[i:i + minibatch]
                lp, ent, v = self.net.evaluate({key: o[idx] for key, o in obs.items()}, act[idx])
                ratio = (lp - old[idx]).exp()
                a = a_all[idx]
                pg = -torch.min(ratio * a, ratio.clamp(1 - clip, 1 + clip) * a).mean()
                vl = ((v - ret[idx]) ** 2).mean()
                ent_m = ent.mean(0)
                loss = pg + vcoef * vl - (ent_m * self.ent_coef).sum()
                self.opt.zero_grad(set_to_none=True)
                loss.backward()
                torch.nn.utils.clip_grad_norm_(self.net.parameters(), 0.5)
                self.opt.step()
                with torch.no_grad():
                    st["pg"] += pg.detach()
                    st["vl"] += vl.detach()
                    st["kl"] += (old[idx] - lp).mean().detach()
                    st["clip"] += ((ratio - 1).abs() > clip).float().mean().detach()
                    ent_sum += ent_m.detach()
                k += 1
        ent_mean = ent_sum / k
        low = ent_mean < self.ent_floor
        self.ent_coef = torch.where(low, self.ent_coef * ENT_STEP, self.ent_coef / ENT_STEP).clamp(ENT_MIN, ENT_MAX)
        out = {key: round(float(v) / k, 5) for key, v in st.items()}
        out["ent"] = [round(x, 3) for x in ent_mean.tolist()]
        out["ent_coef"] = [round(x, 5) for x in self.ent_coef.tolist()]
        return out

    def state(self) -> dict:
        return {"net": self.net.state_dict(), "opt": self.opt.state_dict(), "ent_coef": self.ent_coef.cpu()}

    def load(self, d: dict) -> None:
        self.net.load_state_dict(d["net"])
        self.opt.load_state_dict(d["opt"])
        self.ent_coef = d["ent_coef"].to(self.rows.device)
