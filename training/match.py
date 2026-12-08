"""Runs one training match: two headless copies of the real game, a host and
a client on localhost, each played by one genome (ai/ai_pilot.gd), and reads
each side's result file (ai/ai_match_stats.gd).

Uses the game's own --host / --join flags and its normal networking, so the
AI trains on exactly the game a person plays.
"""

from __future__ import annotations

import json
import os
import subprocess
import time
from dataclasses import dataclass
from pathlib import Path

READY_LINE = "[ai] ready"
HOST_READY_TIMEOUT = 30.0
# Real seconds a match may take on top of its game length before it is killed.
MATCH_SLACK = 40.0


@dataclass
class MatchConfig:
    godot: Path
    project: Path
    seconds: float
    speed: float
    # The host's server removes and adds a random piece every few seconds (--ai-shuffle).
    shuffle: bool = True


def find_godot() -> Path:
    """$GODOT, else the Summer Engine install, else its usual folders (same
    lookup as tools/play_vs_ai.ps1). Summer installed from the Claude desktop
    app lands in Packages\\Claude_<id>\\LocalCache\\Local\\SummerEngine, which
    is the only place a normal terminal sees it."""
    env = os.environ.get("GODOT")
    if env:
        return Path(env)
    install = Path.home() / ".summer" / "engine-install.json"
    if install.exists():
        binary = Path(json.loads(install.read_text(encoding="utf-8"))["binary"])
        if binary.exists():
            return binary
    local = Path(os.environ.get("LOCALAPPDATA", Path.home() / "AppData" / "Local"))
    candidates = [local / "SummerEngine" / "current" / "Summer.exe"]
    candidates += sorted(local.glob("Packages/*/LocalCache/Local/SummerEngine/current/Summer.exe"))
    for c in candidates:
        if c.exists():
            return c
    raise FileNotFoundError("Engine not found. Set GODOT to Summer.exe or godot.exe.")


def _launch(cfg: MatchConfig, role: str, port: int, genome: Path, out: Path, log: Path) -> subprocess.Popen:
    args = [
        str(cfg.godot), "--headless", "--path", str(cfg.project), "--",
        f"--{role}", f"--port={port}", f"--ai={genome}", f"--ai-out={out}",
        f"--ai-seconds={cfg.seconds}", f"--ai-speed={cfg.speed}", "--ai-wait=30",
    ]
    if role == "host" and cfg.shuffle:
        args.append("--ai-shuffle=1")
    flags = subprocess.CREATE_NO_WINDOW if os.name == "nt" else 0
    with open(log, "w", encoding="utf-8") as f:
        return subprocess.Popen(args, stdout=f, stderr=subprocess.STDOUT, creationflags=flags)


def _read(path: Path) -> dict | None:
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def run_match(cfg: MatchConfig, host_genome: Path, client_genome: Path, port: int, work: Path) -> tuple[dict, dict] | None:
    """(host result, client result), or None if the match broke down."""
    work.mkdir(parents=True, exist_ok=True)
    host_out, client_out = work / "host.json", work / "client.json"
    for p in (host_out, client_out):
        p.unlink(missing_ok=True)
    host_log = work / "host.log"
    host = _launch(cfg, "host", port, host_genome, host_out, host_log)
    procs = [host]
    try:
        deadline = time.monotonic() + HOST_READY_TIMEOUT
        while READY_LINE not in host_log.read_text(encoding="utf-8", errors="ignore"):
            if time.monotonic() > deadline or host.poll() is not None:
                return None
            time.sleep(0.1)
        procs.append(_launch(cfg, "join", port, client_genome, client_out, work / "client.log"))
        limit = time.monotonic() + cfg.seconds / cfg.speed + MATCH_SLACK
        for p in procs:
            p.wait(timeout=max(1.0, limit - time.monotonic()))
    except subprocess.TimeoutExpired:
        return None
    finally:
        for p in procs:
            if p.poll() is None:
                p.kill()
    a, b = _read(host_out), _read(client_out)
    if a is None or b is None:
        return None
    return a, b
