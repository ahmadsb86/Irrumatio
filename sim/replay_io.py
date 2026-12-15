"""Clips in and game states out: the files shared with the game's replay mode
(replay/replay_clip.gd, replay/replay_recorder.gd), and running the game."""

import json
import os
import subprocess
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

PROJECT = Path(__file__).resolve().parent.parent
FIELDS = [
    "x", "y", "z", "vx", "vy", "vz", "yaw", "pitch", "on_floor", "health", "points",
    "respawn_left", "respawn_pending", "fov", "build_equipped", "knockback_timer", "grounded_time", "can_attack",
    "stun_left", "heavy_stunned", "item", "smoke_left", "impulse_left", "charge",
]


@dataclass
class Clip:
    """Inputs for both players: bits (T, 2) int, dyaw / dpitch (T, 2) radians."""

    bits: np.ndarray
    dyaw: np.ndarray
    dpitch: np.ndarray
    # Optional start state per player: None or {"pos": (x, y, z), "yaw": float, "pitch": float}.
    starts: list = field(default_factory=lambda: [None, None])
    # Extra pieces: (x, y, z, "floor" | "ramp:dx,0,dz").
    pieces: list = field(default_factory=list)

    @property
    def ticks(self) -> int:
        return int(self.bits.shape[0])

    def to_json(self) -> dict:
        actions = []
        for p in range(2):
            actions.append([[int(self.bits[t, p]), float(self.dyaw[t, p]), float(self.dpitch[t, p])] for t in range(self.ticks)])
        players = []
        for s in self.starts:
            players.append(None if s is None else {"pos": list(map(float, s["pos"])), "yaw": float(s["yaw"]), "pitch": float(s.get("pitch", 0.0))})
        return {"ticks": self.ticks, "players": players, "pieces": [list(p) for p in self.pieces], "actions": actions}


def engine_path() -> str:
    env = os.environ.get("GODOT")
    if env:
        return env
    install = Path.home() / ".summer" / "engine-install.json"
    binary = Path(json.loads(install.read_text())["binary"])
    if binary.exists():
        return str(binary)
    # Installed from inside the Claude desktop app: its AppData is virtualized, so
    # a recorded %LOCALAPPDATA% path really lives under Packages/Claude_*/LocalCache/Local.
    local = Path(os.environ.get("LOCALAPPDATA", ""))
    try:
        rest = binary.relative_to(local)
    except ValueError:
        return str(binary)
    for pkg in sorted((local / "Packages").glob("Claude_*")):
        real = pkg / "LocalCache" / "Local" / rest
        if real.exists():
            return str(real)
    return str(binary)


def start_game(clip_path: Path, out_path: Path, log_path: Path) -> subprocess.Popen:
    """Plays one clip in a headless game, one physics tick per frame. --max-fps
    keeps it at real time: the server's heavy-swing rate check reads the wall
    clock, and would refuse honest heavies in a run faster than real time."""
    args = [
        engine_path(), "--headless", "--fixed-fps", "165", "--max-fps", "165", "--path", str(PROJECT),
        "--", f"--replay={clip_path}", f"--replay-out={out_path}",
    ]
    log = open(log_path, "w")
    return subprocess.Popen(args, stdout=log, stderr=subprocess.STDOUT)


def run_clips(clips: list, work: Path, parallel: int = 8) -> list:
    """Plays every clip in the real game; returns each one's recorded output
    (dict with 'ticks' (T, 2, F) array and 'pieces' list), or None on failure."""
    work.mkdir(parents=True, exist_ok=True)
    jobs = []
    for i, clip in enumerate(clips):
        cp = work / f"clip_{i:04d}.json"
        cp.write_text(json.dumps(clip.to_json()))
        jobs.append((cp, work / f"out_{i:04d}.json", work / f"log_{i:04d}.txt"))
    results = [None] * len(clips)
    running = []
    nxt = 0
    while nxt < len(jobs) or running:
        while nxt < len(jobs) and len(running) < parallel:
            cp, op, lp = jobs[nxt]
            if op.exists():
                op.unlink()
            running.append((nxt, start_game(cp, op, lp)))
            nxt += 1
        i, proc = running.pop(0)
        proc.wait()
        op = jobs[i][1]
        if op.exists():
            data = json.loads(op.read_text())
            results[i] = {"ticks": np.array(data["ticks"], dtype=np.float64), "pieces": data["pieces"], "clouds": data.get("clouds", [])}
    return results
