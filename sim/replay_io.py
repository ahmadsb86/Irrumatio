"""Clips in and game states out: the files shared with the game's replay mode
(replay/replay_clip.gd, replay/replay_recorder.gd), and running the game."""

import json
import os
import subprocess
from dataclasses import dataclass, field
from pathlib import Path

import numpy as np

PROJECT = Path(__file__).resolve().parent.parent
# ReplayRecorder.FIELDS and MATCH_FIELDS.
FIELDS = [
    "x", "y", "z", "vx", "vy", "vz", "yaw", "pitch", "on_floor", "health", "points", "respawn_left",
    "respawn_pending", "fov", "build_equipped", "knockback_timer", "grounded_time", "can_attack", "stun_left",
    "heavy_stunned", "item", "smoke_left", "impulse_left", "charge", "owns_bat", "has_bat", "credits", "bricks",
    "buy_bat", "buy_slide", "buy_impulse", "buy_smoke", "buy_cross", "buy_ortho", "buy_zone", "slides", "slide_on",
    "slide_cd", "bhop_count", "time_on_ground", "momentum", "wall_on", "wall_push", "protect", "swing_kept",
    "last_build", "stock_cross", "stock_ortho", "stock_zone", "capture_x", "capture_z", "capture_time", "bat_fly", "bat_x", "bat_y", "bat_z", "smoke_fly",
    "smoke_x", "smoke_y", "smoke_z", "impulse_fly", "impulse_x", "impulse_y", "impulse_z",
]
MATCH_FIELDS = [
    "flag0_state", "flag1_state", "flag0_carrier", "flag1_carrier", "flag0_x", "flag0_y", "flag0_z", "flag1_x",
    "flag1_y", "flag1_z", "flag0_left", "flag1_left", "mint0", "mint1", "mint2", "mint3", "mint4", "clock0", "clock1",
    "clock2", "clock3", "clock4", "match_time", "win_left",
]

GAME_TIMEOUT = 300.0  # seconds one replay may take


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
    # A real match (arena, flags, mints, shop); False: the old line with the full loadout.
    match: bool = False
    respawn_delay: float = 0.0
    buy_time: float = 0.0
    # Changes made just before a tick's inputs (ReplayDriver._apply_event, scenarios.apply_event).
    events: list = field(default_factory=list)
    name: str = "line"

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
        return {"ticks": self.ticks, "players": players, "pieces": [list(p) for p in self.pieces], "actions": actions,
                "match": self.match, "respawn_delay": self.respawn_delay, "buy_time": self.buy_time, "events": self.events}


def engine_path() -> str:
    """The same order as tools/find_engine.ps1: $GODOT, Summer 1.0's newest engine, the one 0.8
    recorded, the kept copy of 0.8.8."""
    env = os.environ.get("GODOT")
    if env:
        return env
    local = Path(os.environ.get("LOCALAPPDATA", ""))
    # Installed from inside the Claude desktop app, whose AppData is virtualized, so a
    # %LOCALAPPDATA% path may really live under Packages/Claude_*/LocalCache/Local.
    places = [local, *(p / "LocalCache" / "Local" for p in sorted((local / "Packages").glob("Claude_*")))]
    for place in places:
        new = sorted(place.glob("Summer/engines/summerengine-*/summerengine.exe"), key=lambda p: p.stat().st_mtime)
        if new:
            return str(new[-1])
    found = []
    install = Path.home() / ".summer" / "engine-install.json"
    if install.exists():
        binary = Path(json.loads(install.read_text())["binary"])
        found.append(binary)
        if binary.is_relative_to(local):
            found += [place / binary.relative_to(local) for place in places[1:]]
    found.append(Path.home() / "Desktop" / "Summer Engine" / "engine-0.8.8" / "Summer.exe")
    for path in found:
        if path.exists():
            return str(path)
    raise FileNotFoundError("Summer's engine was not found. Open the project in Summer once, or set GODOT to it.")


def start_game(clip_path: Path, out_path: Path, log_path: Path) -> subprocess.Popen:
    """Plays one clip in a headless game, one physics tick per frame, as fast as
    it goes: every clock a rule reads counts ticks in a replay (ReplayClock)."""
    args = [
        engine_path(), "--headless", "--fixed-fps", "165", "--path", str(PROJECT),
        "--", f"--replay={clip_path}", f"--replay-out={out_path}",
    ]
    log = open(log_path, "w")
    return subprocess.Popen(args, stdout=log, stderr=subprocess.STDOUT)


def run_clips(clips: list, work: Path, parallel: int = 8) -> list:
    """Plays every clip in the real game; returns each one's recorded output
    (dict with 'ticks' (T, 2, F) and 'match' (T, G) arrays and the change logs), or None on failure."""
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
        try:
            proc.wait(timeout=GAME_TIMEOUT)
        except subprocess.TimeoutExpired:  # a script error: the replay never ends by itself
            proc.kill()
        op = jobs[i][1]
        if op.exists():
            data = json.loads(op.read_text())
            data["ticks"] = np.array(data["ticks"], dtype=np.float64)
            data["match"] = np.array(data["match"], dtype=np.float64)
            results[i] = data
    return results
