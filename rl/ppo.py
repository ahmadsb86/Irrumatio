"""PPO: the rollout buffer, advantages (GAE) and the clipped update."""

from dataclasses import dataclass

import torch

from .net import Policy


@dataclass
class Settings:
    steps: int = 8  # decisions per rollout (short: the sim is slow per match, so more updates matter more)
    gamma: float = 0.997
    lam: float = 0.95
    epochs: int = 4
    minibatches: int = 4
    clip: float = 0.2
    lr: float = 3e-4
    lr_end: float = 1e-4
    entropy: float = 0.01
    entropy_end: float = 0.003
    value_coef: float = 0.5
    max_grad: float = 0.5
    reward_scale: float = 0.1  # rewards up to 10 -> value targets near 1


class Buffer:
    """One rollout of (T, N) samples, N = 2 * envs player slots."""

    def __init__(self, T: int, N: int, obs_size: int, device: torch.device, act_dims: int = 5):
        z = lambda *s, dt=torch.float32: torch.zeros(T, N, *s, dtype=dt, device=device)  # noqa: E731
        self.obs = z(obs_size, dt=torch.float16)
        self.act = z(act_dims, dt=torch.long)
        self.logp, self.value, self.reward = z(), z(), z()
        self.done = z(dt=torch.bool)
        self.learn = z(dt=torch.bool)
        self.T = T

    def advantages(self, last_value: torch.Tensor, s: Settings):
        adv = torch.zeros_like(self.reward)
        gae = torch.zeros_like(last_value)
        for t in reversed(range(self.T)):
            nxt = last_value if t == self.T - 1 else self.value[t + 1]
            alive = (~self.done[t]).float()
            delta = self.reward[t] * s.reward_scale + s.gamma * nxt * alive - self.value[t]
            gae = delta + s.gamma * s.lam * alive * gae
            adv[t] = gae
        return adv, adv + self.value


def update(
    policy: Policy, opt: torch.optim.Optimizer, buf: Buffer, last_value: torch.Tensor, s: Settings, frac: float, keep=None
) -> dict:
    """One PPO update on the learner's samples (or `keep` (T, N), when several
    learners share the buffer). frac (0..1) is training progress."""
    adv, ret = buf.advantages(last_value, s)
    keep = (buf.learn if keep is None else keep).reshape(-1)
    obs = buf.obs.reshape(-1, buf.obs.shape[-1])[keep]
    act = buf.act.reshape(-1, buf.act.shape[-1])[keep]
    old_logp = buf.logp.reshape(-1)[keep]
    adv, ret = adv.reshape(-1)[keep], ret.reshape(-1)[keep]
    adv = (adv - adv.mean()) / (adv.std() + 1e-8)
    lr = s.lr + (s.lr_end - s.lr) * frac
    ent_coef = s.entropy + (s.entropy_end - s.entropy) * frac
    for group in opt.param_groups:
        group["lr"] = lr
    n = obs.shape[0]
    size = max(1, n // s.minibatches)
    stats = {"policy_loss": 0.0, "value_loss": 0.0, "entropy": 0.0, "clip_frac": 0.0, "approx_kl": 0.0}
    count = 0
    for _ in range(s.epochs):
        order = torch.randperm(n, device=obs.device)
        for start in range(0, n, size):
            idx = order[start : start + size]
            logp, entropy, value = policy.evaluate(obs[idx].float(), act[idx])
            ratio = torch.exp(logp - old_logp[idx])
            a = adv[idx]
            pg = -torch.min(ratio * a, ratio.clamp(1 - s.clip, 1 + s.clip) * a).mean()
            vl = (value - ret[idx]).square().mean()
            ent = entropy.mean()
            loss = pg + s.value_coef * vl - ent_coef * ent
            opt.zero_grad(set_to_none=True)
            loss.backward()
            torch.nn.utils.clip_grad_norm_(policy.parameters(), s.max_grad)
            opt.step()
            with torch.no_grad():
                stats["policy_loss"] += pg.item()
                stats["value_loss"] += vl.item()
                stats["entropy"] += ent.item()
                stats["clip_frac"] += ((ratio - 1).abs() > s.clip).float().mean().item()
                stats["approx_kl"] += (old_logp[idx] - logp).mean().item()
            count += 1
    out = {k: v / count for k, v in stats.items()}
    out.update(samples=n, lr=lr, entropy_coef=ent_coef)
    return out
