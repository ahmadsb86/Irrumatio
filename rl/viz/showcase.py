"""Whole bot-v-bot games in the real game, for the top-down viewer.

    python -m rl.viz --showcase 3              # 3 games of the exported bot vs itself
    python -m rl.viz --showcase 3 --to 7       # first to 7 points (the default)

Training rounds are too slow in wall time to watch whole (8192 run at once),
so this plays the exported bot (ai/macro_policy.json, python -m rl.mexport)
in the game itself: per game, a headless host whose player is a bot and a
headless bot that joins it, in real time, on their own port. The host's bot
records each decision (AiGameRecord) until a side has --to points or
--max-minutes pass. Run it after training: it uses the CPU, so running it
during training would slow training down. Games go to runs/showcase/.
"""

import json
import subprocess
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
PROJECT = HERE.parent.parent
OUT = PROJECT / "runs" / "showcase"


def find_engine() -> str:
    cmd = f". '{PROJECT / 'tools' / 'find_engine.ps1'}'; Find-Engine"
    path = subprocess.run(["powershell", "-NoProfile", "-Command", cmd], capture_output=True, text=True).stdout.strip()
    if not path:
        raise SystemExit("Summer.exe not found (set GODOT, see tools/find_engine.ps1)")
    return path


def play(games: int, to: int, max_minutes: float, policy: str, port0: int = 9921) -> list[Path]:
    engine = find_engine()
    OUT.mkdir(parents=True, exist_ok=True)
    procs, files = [], []
    for g in range(games):
        port = port0 + g
        out = OUT / f"game_{g:02d}.json"
        out.unlink(missing_ok=True)
        files.append(out)
        base = [engine, "--headless", "--path", str(PROJECT), "--"]
        record = [f"--ai-record={out}", f"--ai-game-to={to}", f"--ai-game-seconds={max_minutes * 60}",
                  f"--ai-record-title=game {g + 1}: bot vs bot, first to {to}"]
        host = subprocess.Popen(base + ["--host", f"--port={port}", f"--ai={policy}"] + record,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        time.sleep(3)
        bot = subprocess.Popen(base + ["--join", f"--port={port}", f"--ai={policy}"],
                               stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        procs.append((host, bot))
    print(f"playing {games} game(s) to {to} points in real time (at most {max_minutes:g} min)...", flush=True)
    t0 = time.time()
    while any(h.poll() is None for h, _ in procs):
        time.sleep(5)
        done = sum(h.poll() is not None for h, _ in procs)
        print(f"  {(time.time() - t0) / 60:.1f} min, {done}/{games} finished", flush=True)
        if time.time() - t0 > max_minutes * 60 + 60:
            break
    for h, b in procs:
        for p in (h, b):
            if p.poll() is None:
                p.kill()
    return [f for f in files if f.exists()]


def load(files: list[Path]) -> list[dict]:
    out = []
    for f in files:
        try:
            out.append(json.loads(f.read_text()))
        except ValueError:
            print(f"skipping {f}: not finished writing")
    return out
