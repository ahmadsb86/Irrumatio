"""The bot's networks. The actor sees what a player sees and remembers with a GRU; the critic is
only for training and also gets the other player's view. Heads: move, jump, capture, use, then
the turn knowing the use, then the pitch knowing both."""

import torch
import torch.nn as nn
import torch.nn.functional as F

BINS, TOP = 161, 4.0  # the critic's histogram of outcomes
MEMORY = 512


def layer(i: int, o: int, gain: float = 2**0.5) -> nn.Linear:
    m = nn.Linear(i, o)
    nn.init.orthogonal_(m.weight, gain)
    nn.init.zeros_(m.bias)
    return m


class Eyes(nn.Module):
    """Numbers and the two maps to one vector."""

    def __init__(self, vec: int, size: dict, width: int):
        super().__init__()
        self.codes = nn.Embedding(size["CODES"], 8)
        nn.init.normal_(self.codes.weight, std=0.5)
        self.vec, self.near, self.far = layer(vec, 384), layer(size["GRID"] * 8, 256), layer(size["FAR"], 128)
        self.norm = nn.LayerNorm(768)
        self.mix = layer(768, width)
        self.block = nn.Sequential(nn.LayerNorm(width), layer(width, width), nn.SiLU(), layer(width, width, 0.1))

    def forward(self, vec, near, far):
        near = self.codes(near.int()).flatten(-2)
        far = far.to(vec.dtype) * 0.5
        x = torch.cat([self.vec(vec), self.near(near), self.far(far)], -1)
        x = F.silu(self.mix(F.silu(self.norm(x))))
        return x + self.block(x)


def segments(first: torch.Tensor):
    """Cuts (T, B) sequences where a match starts inside one, so that the GRU can run them whole.
    Returns how to gather the pieces and how to put the outputs back."""
    T, B = first.shape
    cut = first.clone()
    cut[0] = False
    tt, bb = torch.nonzero(cut, as_tuple=True)
    if len(tt) == 0:
        return None
    order = torch.argsort(bb * T + tt)
    tt, bb = tt[order], bb[order]
    column = torch.arange(B, device=first.device).expand(T, B).clone()
    begin = torch.zeros_like(column)
    number = torch.arange(len(tt), device=first.device) + B
    stamp = torch.where(cut, 0, -1).long()
    stamp[tt, bb] = number
    stamp = stamp.cummax(0).values
    column = torch.where(stamp >= 0, stamp, column)
    start_of = torch.cat([torch.zeros(B, dtype=torch.long, device=first.device), tt])
    begin = start_of[column]
    steps = torch.arange(T, device=first.device)[:, None]
    source = (tt[None] + steps).clamp(max=T - 1)
    return source, bb, steps - begin, column


def remember(gru: nn.GRU, x: torch.Tensor, h: torch.Tensor, first: torch.Tensor):
    """(T, B, W) through the memory, forgetting where first is set."""
    h = h * (~first[0]).to(h.dtype)[None, :, None]
    cut = segments(first)
    if cut is None:
        return gru(x, h.contiguous())[0]
    source, bb, row, column = cut
    more = x[source, bb[None].expand_as(source)]
    zero = torch.zeros(1, len(bb), h.shape[-1], dtype=h.dtype, device=h.device)
    y = gru(torch.cat([x, more], 1), torch.cat([h, zero], 1).contiguous())[0]
    return y[row, column]


class Actor(nn.Module):
    def __init__(self, size: dict, width: int = 512):
        super().__init__()
        self.size = size
        self.eyes = Eyes(size["VEC"], size, width)
        self.gru = nn.GRU(width, MEMORY)
        self.norm = nn.LayerNorm(MEMORY)
        self.first_heads = [size["MOVES"], size["JUMPS"], 2, size["USES"]]
        self.body = layer(MEMORY, sum(self.first_heads), 0.01)
        self.use_in, self.yaw_in = nn.Embedding(size["USES"], 128), nn.Embedding(size["YAWS"], 128)
        self.aim = layer(MEMORY, 128)
        self.yaw, self.pitch = layer(128, size["YAWS"], 0.01), layer(128, size["PITCHES"], 0.01)
        self.guess = layer(MEMORY, 32 + 24 + 7, 0.1)  # where the other one is and what it holds
        with torch.no_grad():
            self.body.bias[size["MOVES"]] = 1.0  # jump a quarter of the time at first

    def think(self, vec, near, far, h, first):
        return self.norm(remember(self.gru, self.eyes(vec, near, far), h, first))

    def step(self, vec, near, far, h):
        y, h = self.gru(self.eyes(vec, near, far)[None], h)
        return self.norm(y[0]), h

    def body_logits(self, y, mask):
        out = list(self.body(y).float().split(self.first_heads, -1))
        uses = self.size["USES"]
        out[2] = torch.stack([out[2][..., 0], out[2][..., 1].masked_fill(mask[..., uses] == 0, -1e9)], -1)
        out[3] = out[3].masked_fill(mask[..., :uses] == 0, -1e9)
        return out

    def aim_logits(self, y, use, yaw=None):
        a = self.aim(y) + self.use_in(use)
        if yaw is None:
            return self.yaw(F.silu(a)).float(), a
        return self.pitch(F.silu(a + self.yaw_in(yaw))).float()

    def act(self, y, mask, sharp: float = 1.0):
        """Samples a choice: (N, 6) and its log probability."""
        acts, logp = [], 0
        for l in self.body_logits(y, mask):
            acts.append(pick(l * sharp))
            logp = logp + chosen(l, acts[-1])
        l, _ = self.aim_logits(y, acts[3])
        acts.append(pick(l * sharp))
        logp = logp + chosen(l, acts[-1])
        l = self.aim_logits(y, acts[3], acts[4])
        acts.append(pick(l * sharp))
        return torch.stack(acts, -1), logp + chosen(l, acts[-1])

    def judge(self, y, mask, act):
        """Log probability of choices made and each head's entropy (share of the most it can be),
        and how forgotten its tools are: the mean -log chance of every use it could make."""
        logits = self.body_logits(y, mask)
        logits.append(self.aim_logits(y, act[..., 3])[0])
        logits.append(self.aim_logits(y, act[..., 3], act[..., 4]))
        logp, ent = 0, []
        for i, l in enumerate(logits):
            lp = l.log_softmax(-1)
            if i == 3:
                can = l > -1e8
                forgot = -(lp.clamp(min=-12) * can).sum(-1) / can.sum(-1)
            logp = logp + lp.gather(-1, act[..., i : i + 1].long()).squeeze(-1)
            e = -(lp.exp() * lp.clamp(min=-50)).sum(-1)
            if i in (2, 3):
                most = (l > -1e8).sum(-1).clamp(min=1).float().log()
                e = torch.where(most > 0, e / most.clamp(min=0.1), torch.zeros_like(e))
                ent.append((e.sum(), (most > 0).sum()))
            else:
                e = e / torch.log(torch.tensor(float(l.shape[-1])))
                ent.append((e.sum(), e.numel()))
        return logp, torch.stack([s / max(int(n), 1) for s, n in ent]), forgot.mean()


def pick(logits):
    g = -torch.log(-torch.log(torch.rand_like(logits).clamp(1e-9, 1 - 1e-7)))
    return (logits + g).argmax(-1)


def chosen(logits, act):
    return logits.log_softmax(-1).gather(-1, act[..., None]).squeeze(-1)


class Critic(nn.Module):
    def __init__(self, size: dict, width: int = 512):
        super().__init__()
        self.eyes = Eyes(size["VEC"] * 2, size, width)
        self.gru = nn.GRU(width, MEMORY)
        self.norm = nn.LayerNorm(MEMORY)
        self.out = layer(MEMORY, BINS, 0.01)
        self.register_buffer("at", torch.linspace(-TOP, TOP, BINS))

    def forward(self, vec, other, near, far, h, first):
        y = self.norm(remember(self.gru, self.eyes(torch.cat([vec, other], -1), near, far), h, first))
        return self.out(y).float()

    def carry(self, vec, other, near, far, h, first):
        """The memory after these steps, with the values: (T, B), (1, B, M)."""
        x = self.eyes(torch.cat([vec, other], -1), near, far)
        y = remember(self.gru, x, h, first)
        return self.value(self.out(self.norm(y)).float()), y[-1:].clone()

    def value(self, logits):
        return (logits.softmax(-1) * self.at).sum(-1)

    def loss(self, logits, target):
        """Cross entropy to a bell around the target (HL-Gauss)."""
        w = self.at[1] - self.at[0]
        edges = torch.cat([self.at - w / 2, self.at[-1:] + w / 2])
        z = torch.special.erf((edges - target.clamp(-TOP, TOP)[..., None]) / (2**0.5 * 0.75 * w))
        p = (z[..., 1:] - z[..., :-1]) / (z[..., -1:] - z[..., :1])
        return -(p * logits.log_softmax(-1)).sum(-1)
