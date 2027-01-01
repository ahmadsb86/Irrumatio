"""The bot's net: reads the board from the mover's side, says which moves look good and how likely it captures next."""
import io, pathlib
import torch, torch.nn as nn, torch.nn.functional as F
from . import game as G

class Block(nn.Module):
    def __init__(s, c, wide):
        super().__init__(); s.a, s.b = nn.Conv2d(c, c, 3, padding=1, bias=False), nn.Conv2d(c, c, 3, padding=1, bias=False)
        s.n, s.m = nn.BatchNorm2d(c), nn.BatchNorm2d(c); s.g = nn.Linear(2 * c, c) if wide else None
    def forward(s, x):
        y = F.relu(s.n(s.a(x)))
        if s.g is not None: y = y + s.g(torch.cat([y.mean((2, 3)), y.amax((2, 3))], 1))[:, :, None, None]
        return F.relu(x + s.m(s.b(y)))

class Net(nn.Module):
    """Two layers at full size for what stands where, then the thinking on a board of half the size, which costs a quarter.
    The moves are read off at both players' squares from both."""
    def __init__(s, c=96, d=6, e=32):
        super().__init__(); s.size = (c, d, e)
        s.first = nn.Sequential(nn.Conv2d(G.PLANES, e, 3, padding=1, bias=False), nn.BatchNorm2d(e), nn.ReLU(), nn.Conv2d(e, e, 3, padding=1, bias=False), nn.BatchNorm2d(e), nn.ReLU())
        s.down = nn.Sequential(nn.Conv2d(e, c, 4, stride=2, padding=(1, 2), bias=False), nn.BatchNorm2d(c)); s.facts = nn.Linear(G.SEEN - G.PLANES * G.L * G.W, c)
        s.body = nn.Sequential(*[Block(c, i % 2 == 1) for i in range(d)])
        s.near = nn.Linear(G.PLANES * 25 + e, 192)   # the 5 x 5 squares around the mover, as they are
        s.mix = nn.Sequential(nn.Linear(4 * c + 2 * e + 192 + G.SEEN - G.PLANES * G.L * G.W, 320), nn.ReLU()); s.pi, s.v = nn.Linear(320, G.ACTS), nn.Sequential(nn.Linear(320, 64), nn.ReLU(), nn.Linear(64, 1))
    def forward(s, x):
        x = x.to(s.pi.weight.dtype) * .004; k, n = G.PLANES * G.L * G.W, len(x); facts = x[:, k:]; x = x[:, :k].view(n, G.PLANES, G.L, G.W)
        i, j = x[:, 7].flatten(1).argmax(1), x[:, 8].flatten(1).argmax(1); b = torch.arange(n, device=x.device)
        pad = F.pad(x, (2, 2, 2, 2)).permute(0, 2, 3, 1); o = torch.arange(5, device=x.device)
        patch = pad[b[:, None, None], (i // G.W)[:, None, None] + o[None, :, None], (i % G.W)[:, None, None] + o[None, None, :]].flatten(1)
        f = s.first(x.to(memory_format=torch.channels_last)); h = s.body(F.relu(s.down(f) + s.facts(facts)[:, :, None, None]))
        me, it = f[b, :, i // G.W, i % G.W], f[b, :, j // G.W, j % G.W]
        hm, hi = h[b, :, (i // G.W) // 2, (i % G.W + 1) // 2], h[b, :, (j // G.W) // 2, (j % G.W + 1) // 2]
        h = s.mix(torch.cat([hm, hi, h.mean((2, 3)), h.amax((2, 3)), me, it, F.relu(s.near(torch.cat([patch, me], 1))), facts], 1))
        return s.pi(h), torch.tanh(s.v(h)[:, 0].float())

def fast(net):
    """A half-precision copy to play with, its norms folded into the filters."""
    from torch.nn.utils.fusion import fuse_conv_bn_eval as fuse
    m = Net(*net.size).to(G.dev); m.load_state_dict(net.state_dict()); m.eval(); q = m.first
    m.first = nn.Sequential(fuse(q[0], q[1]), nn.ReLU(), fuse(q[3], q[4]), nn.ReLU()); m.down = fuse(m.down[0], m.down[1])
    for b in m.body: b.a, b.b, b.n, b.m = fuse(b.a, b.n), fuse(b.b, b.m), nn.Identity(), nn.Identity()
    return (m if G.CPU else m.half()).to(memory_format=torch.channels_last).requires_grad_(False)
def load(path):
    d = torch.load(io.BytesIO(pathlib.Path(path).read_bytes()), map_location=G.dev, weights_only=True); n = Net(*d["size"]).to(G.dev)
    for k, w in n.state_dict().items():   # settings added since: the old bot takes no notice of them
        o = d["net"][k]
        if o.shape != w.shape: z = torch.zeros_like(w); z[:, :o.shape[1]] = o; d["net"][k] = z
    n.load_state_dict(d["net"]); return n, d
