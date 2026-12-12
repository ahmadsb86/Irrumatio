"""Test set for the skill bot: rounds against the scripted players
(rl/tactics.py) on plain bridges and on scenario starts that a person would set
up: a ramp wall in front of the bot, gaps in the bridge.

    python -m rl.skeval --run NAME [--envs 2048]
    python -m rl.skeval --tactician          # the scripted teacher itself

Each match plays one training round (first point wins, 20 s = draw), all
matchups at once. The bot plays side 0 in even matches, side 1 in odd ones. Results go to runs/NAME/skeval.json.
"""

import argparse
import json

import torch

from sim import config as C
from sim import fast

from . import tactics as T
from .menv import MacroEnv
from .mnet import MacroPolicy
from .train import RUNS

SCENARIOS = ("plain", "wall", "gap", "walls")


MATCHUPS = [(n, "plain") for n in T.NAMES] + [("idle", sc) for sc in SCENARIOS[1:]]


class ScenarioEnv(MacroEnv):
    """Plain starts, plus each match's scenario pieces placed in the bot's frame.
    scen (E,) long: index into SCENARIOS."""

    def __init__(self, envs: int, device, scen: torch.Tensor, seed: int = 5, seconds: float = 20.0):
        self.scen = scen
        self.bot_side = torch.arange(envs, device=device) % 2
        super().__init__(envs, device, round_seconds=seconds, seed=seed)
        self.start_probs = [1.0, 0.0, 0.0, 0.0]
        self.start_round(torch.ones(envs, dtype=torch.bool, device=self.device))

    def start_round(self, mask: torch.Tensor) -> None:
        super().start_round(mask)
        if not hasattr(self, "scen"):
            return
        E, dev = self.E, self.device
        side = self.bot_side
        last = C.LINE_LENGTH - 1
        wx = lambda x: torch.where(side == 0, x, last - x)  # noqa: E731 (the bot's x -> world)
        full = lambda v: torch.full((E,), v, dtype=torch.long, device=dev)  # noqa: E731
        toward_bot = torch.where(side == 0, 1, 0)  # AXES index of world -x / +x
        for x, scs in ((3, ("wall", "walls")), (12, ("walls",))):
            sel = mask & sum((self.scen == SCENARIOS.index(n)) for n in scs).bool()
            cells = torch.stack([wx(full(x)), full(C.LINE_Y + 1), full(0)], 1)
            self.m.world.add(sel, cells, full(C.RAMP), toward_bot, full(0))
        gap = mask & (self.scen == SCENARIOS.index("gap"))
        for x in (4, 5, 13):
            self.m.world.remove(gap, torch.stack([wx(full(x)), full(C.LINE_Y), full(0)], 1), full(0))


@torch.no_grad()
def evaluate(policy, envs: int, device, greedy: bool = True, matchups=None, seconds: float = 20.0) -> dict:
    """One round per match, every matchup at once (envs split evenly).
    policy: a MacroPolicy, or an int for a scripted kind."""
    matchups = matchups or MATCHUPS
    k = torch.arange(envs, device=device) // 2 % len(matchups)  # both sides of each matchup
    opp = torch.tensor([T.NAMES.index(n) for n, _ in matchups], device=device)[k]
    scen = torch.tensor([SCENARIOS.index(sc) for _, sc in matchups], device=device)[k]
    env = ScenarioEnv(envs, device, scen, seconds=seconds)
    side = env.bot_side
    bot_row = torch.stack([side == 0, side == 1], 1)
    obs = env.observe()
    result = torch.full((envs,), -1, dtype=torch.long, device=device)  # 0 loss, 1 draw, 2 win
    secs = torch.zeros(envs, device=device)
    rows = torch.ones(envs, 2, dtype=torch.bool, device=device)
    while bool((result < 0).any()):
        theirs = T.act_mixed(torch.where(bot_row, -1, opp[:, None].expand(envs, 2)), env.m, env.info)
        if isinstance(policy, int):
            mine = T.act(policy, env.m, env.info)
        else:
            a, _, _ = policy.act(obs.reshape(2 * envs, -1), greedy=greedy)
            mine = a.view(envs, 2)
        option = torch.where(bot_row, mine, theirs)
        ticks = env.ticks.clone()
        obs, _, done, info = env.step(option, rows)
        new = done & (result < 0)
        r = torch.where(info["winner"] == side, 2, torch.where(info["winner"] < 0, 1, 0))
        result = torch.where(new, r, result)
        secs = torch.where(new, (ticks + 18).float() / C.TICKS_PER_SECOND, secs)
    out = {}
    for j, (n, sc) in enumerate(matchups):
        sel = k == j
        r = result[sel]
        w = r == 2
        out[f"{n}/{sc}"] = {
            "win": round(float(w.float().mean()), 3), "draw": round(float((r == 1).float().mean()), 3),
            "loss": round(float((r == 0).float().mean()), 3), "rounds": int(sel.sum()),
            "secs_to_score": round(float(secs[sel][w].mean()) if bool(w.any()) else 0.0, 2),
        }
    return out


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run")
    ap.add_argument("--file", default="ckpt.pt", help="checkpoint in the run folder")
    ap.add_argument("--tactician", action="store_true")
    ap.add_argument("--envs", type=int, default=2048)
    ap.add_argument("--seconds", type=float, default=20.0, help="round length; no score by then is a draw")
    ap.add_argument("--no-compile", action="store_true")
    a = ap.parse_args()
    if not a.no_compile:
        fast.enable()
    dev = torch.device("cuda")
    if a.tactician:
        policy, out_dir = T.TACTICIAN, RUNS / "tactician"
    else:
        ck = torch.load(RUNS / a.run / a.file, map_location=dev, weights_only=False)
        policy = MacroPolicy().to(dev)
        policy.load_state_dict(ck["policy"])
        policy.eval()
        out_dir = RUNS / a.run
    res = evaluate(policy, a.envs, dev, seconds=a.seconds)
    for k, v in res.items():
        print(f"{k:22s} win {v['win']:.2f} draw {v['draw']:.2f} loss {v['loss']:.2f}  ({v['rounds']} rounds, scores in {v['secs_to_score']} s)")
    out_dir.mkdir(parents=True, exist_ok=True)
    (out_dir / "skeval.json").write_text(json.dumps(res, indent=1))


if __name__ == "__main__":
    main()
