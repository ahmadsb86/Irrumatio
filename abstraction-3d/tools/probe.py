"""Quick look (about 15 s each) at rule settings before a full report: python tools/probe.py "CAP=28 OLDEST=1" "HIGH=1 RESPAWN=16" ..."""
import pathlib, sys; sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent.parent))
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent)); from card import *
print(f"{'rules':44s} think  build  luck   skill  stale  turns points duels pieces choices   (+-0.05)  one build")
LAST = '--last' in sys.argv   # also measure how much one build matters (2 minutes each)
for q in [a for a in sys.argv[1:] if a != '--last']:
    A = Arena("base", tuple(q.split())); b = Bot(128, 4); big = Bot(512, 4)
    r = A.play([(b, b, .5), (big, b, .5), (b, Bot(128, 4, 3), .5), (b, b, 1.), (big, b, 0.)], 300, 3); m = r[0]; t = (m.map[..., None] >> (3 * np.arange(H))) & 7
    print(f"{q or 'base':44s} {r[1].a.mean():.2f}   {r[2].a.mean():.2f}   {r[3].a.mean():.2f}   {r[4].a.mean():.2f}   {(m.done != 1).mean():.2f}   {m.t.mean():4.0f}  {m.score.sum(1).mean():.1f}   {m.duels.mean():4.1f}  {(t > 0).sum((1, 2, 3)).mean():4.0f}   {(m.choices / m.decisions).mean():.2f}   " + ('%.3f+-%.3f' % lasting(A, b, 1200) if LAST else ''), flush=True)
