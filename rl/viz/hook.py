"""Hooks a Recorder (record.py) into rl/strain.py's Trainer for the last few
minutes of a run, so python -m rl.viz --run NAME can replay some late
bot-v-bot rounds. Training rounds run slowly in wall time (a 20 s round
takes many updates), so recording starts well before the end, mid-round,
and whatever is still going is saved when training stops.
"""

from .. import options as O
from .. import tactics as T
from .record import Recorder

SELF, SNAP = -1, -2  # strain.py's opponent codes


def opponent_name(code: int) -> str:
    if code == SELF:
        return "itself"
    if code == SNAP:
        return "an older snapshot"
    return f"the scripted {T.NAMES[code]}"


def maybe_start(tr, elapsed_s: float) -> None:
    """Attach the recorder once `--record-minutes` remain."""
    a = tr.a
    if tr.env.recorder is not None or a.record_minutes <= 0:
        return
    if elapsed_s < (a.minutes - a.record_minutes) * 60:
        return
    envs = list(range(min(a.record_envs, a.envs)))
    tr.env.recorder = Recorder(tr.dir / "replays", envs, max_matches=a.record_matches, label=a.run)
    titles(tr)
    print(f"[strain] recording {a.record_matches} rounds from envs {envs} to {tr.dir / 'replays'}", flush=True)


def finish(tr) -> None:
    """Training stops: save the rounds still being recorded."""
    if tr.env.recorder is not None:
        tr.env.recorder.flush()
        print(f"[strain] saved {tr.env.recorder.saved} recorded rounds; python -m rl.viz --run {tr.a.run}", flush=True)


def titles(tr) -> None:
    rec = tr.env.recorder
    if rec is None:
        return
    for e in rec.envs:
        side = int(tr.side[e])
        code = int(tr.opp[e])
        who = "bot vs itself" if code == SELF else f"bot (P{side + 1}) vs {opponent_name(code)}"
        rec.set_title(e, who)


def options(tr, option) -> None:
    """Show each player's current option in the viewer's side panel."""
    rec = tr.env.recorder
    if rec is None or rec.done:
        return
    cat = O.category(option[rec.envs].reshape(-1)).view(-1, 2).tolist()
    for i, e in enumerate(rec.envs):
        rec.set_options(e, [O.NAMES[c] for c in cat[i]])
