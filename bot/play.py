"""Starts the real game for a person and a second, invisible one the bot plays, which joins it."""

import json
import select
import socket
import subprocess
import threading
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
LOGS = ROOT / "runs" / "play"
FIND = ". '{}'; Find-Engine"
HIDDEN = getattr(subprocess, "CREATE_NO_WINDOW", 0)
JOIN_WAIT = 90.0  # a first launch shows its loading screen for a while


def engine() -> str:
    found = subprocess.run(["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-Command", FIND.format(ROOT / "tools" / "find_engine.ps1")],
                           capture_output=True, text=True, creationflags=HIDDEN).stdout.strip()
    if not found:
        raise RuntimeError("Summer Engine not found")
    return found


def free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


class RealGame:
    def __init__(self, person: bool = True):
        self.person = person  # False: a second bot hosts (tests)
        self.games: list[subprocess.Popen] = []
        self.line = None
        self.rest = b""

    def start(self, tell=print) -> None:
        exe = engine()
        LOGS.mkdir(parents=True, exist_ok=True)
        if not (ROOT / ".godot" / "imported").exists():
            tell("Preparing the game")
            self.run([exe, "--headless", "--path", str(ROOT), "--import"], "import").wait()
            self.games.clear()
        tell("Starting the game")
        self.door = socket.create_server(("127.0.0.1", 0))
        self.port = free_port()
        self.exe = exe
        flags = ["--host", "--play"] if self.person else ["--host"]
        self.host = self.run([exe, "--path", str(ROOT), "--", *flags, f"--port={self.port}"], "you")

    def run(self, command: list, name: str) -> subprocess.Popen:
        log = open(LOGS / f"{name}.log", "w")
        game = subprocess.Popen(command, stdout=log, stderr=subprocess.STDOUT, cwd=ROOT, creationflags=HIDDEN)
        log.close()
        self.games.append(game)
        return game

    def join(self, stop: threading.Event) -> bool:
        """The bot's game joins; again if the host was not ready yet."""
        until = time.time() + JOIN_WAIT
        while time.time() < until and not stop.is_set() and self.host.poll() is None:
            port = self.door.getsockname()[1]
            bot = self.run([self.exe, "--headless", "--path", str(ROOT), "--", "--join", f"--port={self.port}", f"--bot={port}"], "bot")
            self.door.settimeout(0.5)
            while bot.poll() is None and not stop.is_set() and self.host.poll() is None:
                if self.line is None:
                    try:
                        self.line = self.door.accept()[0]
                        self.line.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
                    except TimeoutError:
                        continue
                if select.select([self.line], [], [], 0.2)[0]:
                    if self.line.recv(1, socket.MSG_PEEK):
                        return True  # it is in the match and asks
                    break
            self.line = None
            if bot.poll() is None:
                bot.kill()
        return False

    def states(self, stop: threading.Event):
        """The match as the bot's game sees it, whenever it wants an answer; ends with the game."""
        if not self.join(stop):
            return
        while not stop.is_set() and self.host.poll() is None:
            if not select.select([self.line], [], [], 0.2)[0]:
                continue
            try:
                more = self.line.recv(1 << 20)
            except OSError:
                return
            if not more:
                return
            self.rest += more
            while b"\n" in self.rest:
                one, self.rest = self.rest.split(b"\n", 1)
                yield json.loads(one)

    def answer(self, keys: list) -> None:
        try:
            self.line.sendall((json.dumps(keys) + "\n").encode())
        except OSError:
            pass  # the game closed; states() ends

    def close(self, everything: bool = True) -> None:
        """Ends the bot's game, and with `everything` the person's too (they may have only gone to the menu)."""
        if self.line:
            self.line.close()
        host = getattr(self, "host", None)
        ending = [g for g in self.games if g is not host or everything]
        if everything and host and host.poll() is None:  # asked nicely: a game killed while drawing can hang in the graphics driver
            subprocess.run(["taskkill", "/PID", str(host.pid)], capture_output=True, creationflags=HIDDEN)
        for game in ending:
            try:
                game.wait(8)
            except subprocess.TimeoutExpired:
                game.kill()
        if hasattr(self, "door"):
            self.door.close()
