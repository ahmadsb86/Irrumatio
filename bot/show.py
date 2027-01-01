"""The bot in the browser: python -m bot.show (or double-click bot.cmd)

Watch it play itself in the sim, or play it in the real game while the page shows what it
sees, all that goes into its brain and what it chooses. The page is bot/page.html; it only
answers this PC.
"""

import argparse
import json
import threading
import time
import urllib.request
import webbrowser
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path

import numpy as np
import torch

from . import live as L
from . import names as W
from .env import BotEnv
from .play import RealGame

HERE = Path(__file__).parent
FONT = HERE.parent / "fonts" / "SofiaSansSemiCondensed.ttf"
STEP = L.KEYS / 165  # seconds a choice lasts
SPEEDS = (0, 1, 2, 4)


class Stage:
    """What the page shows: the newest frame, and the board whenever it changed."""

    def __init__(self):
        self.news = threading.Condition()
        self.frame: dict = {"mode": "wait"}
        self.pieces: list = []
        self.board = 0  # a number for each different board
        self.count = 0
        self.speed = 1

    def show(self, frame: dict, pieces: list | None = None) -> None:
        with self.news:
            if pieces is not None and pieces != self.pieces:
                self.pieces, self.board = pieces, self.board + 1
            self.frame = frame
            self.count += 1
            self.news.notify_all()

    def next(self, after: int, board: int) -> tuple[int, int, str]:
        with self.news:
            self.news.wait_for(lambda: self.count > after, timeout=5)
            out = dict(self.frame, board=self.board, speed=self.speed)
            if board != self.board:
                out["pieces"] = self.pieces
            return self.count, self.board, json.dumps(out, separators=(",", ":"))


def rounded(a, digits: int = 3) -> list:
    return np.round(np.asarray(a, np.float64), digits).tolist()


def brain(obs: dict, act: np.ndarray, how: dict, ms: float) -> dict:
    """Everything that went in and came out of one choice."""
    return {"vec": rounded(obs["vec"]), "near": obs["near"].tolist(), "far": obs["far"].tolist(), "mask": obs["mask"].tolist(),
            "act": act.tolist(), "chance": [rounded(c) for c in how["chance"]], "guess": [rounded(g) for g in how["guess"]],
            "memory": rounded(how["memory"], 2), "ms": round(ms, 1)}


def scene(a: dict, e: int = 0) -> dict:
    """What a map shows besides the pieces, from the sim's arrays."""
    tele = L.teleports(a, e)
    flags = a["flag_pos"][e].reshape(2, 3).copy()
    for f in range(2):
        if a["flag_state"][e, f] == 1:
            flags[f] = a["pos"][e, 1 - f]
    return {
        "at": rounded(a["pos"][e]), "yaw": rounded(a["yaw"][e]), "points": a["points"][e].tolist(), "flags": rounded(flags),
        "flag_state": a["flag_state"][e].tolist(), "teleports": tele, "links": L.links(tele), "time": round(float(a["match_time"].reshape(-1)[e]), 1),
        "last": rounded(a["mem_pos"][e]), "seen": a["mem_seen"][e].tolist(),
    }


def choose(mind: L.Mind, obs: dict) -> tuple[np.ndarray, dict]:
    t = time.perf_counter()
    act, how = mind.choose(obs)
    return act, brain(obs, act, how, (time.perf_counter() - t) * 1000)


class Watch:
    """The bot against itself in the sim, at the speed the page asks for."""

    def __init__(self, stage: Stage, actor):
        self.stage = stage
        self.stop = threading.Event()
        self.minds = [L.Mind(actor), L.Mind(actor)]
        self.env = BotEnv(1, threads=1, slots=1024, bank=0, seed=int(time.time()))
        self.env.settings(practice=0.0, delays=0.0, from_bank=0.0)
        self.env.reset()

    def run(self) -> None:
        e, a = self.env, self.env.match.arrays()
        due = time.perf_counter()
        while not self.stop.is_set():
            if self.stage.speed == 0:
                self.stop.wait(0.05)
                due = time.perf_counter()
                continue
            act, brains = np.zeros((1, 2, 6), np.int32), []
            for p in range(2):
                act[0, p], b = choose(self.minds[p], {k: e.obs[k][0, p] for k in L.OBS})
                brains.append(b)
            self.stage.show({"mode": "watch", **scene(a), "brains": brains}, L.board(a))
            e.step(act)
            if e.done[0]:
                for m in self.minds:
                    m.forget()
            due += STEP / self.stage.speed
            wait = due - time.perf_counter()
            if wait > 0:
                self.stop.wait(wait)
            elif wait < -0.5:
                due = time.perf_counter()


class Play:
    """The bot against a person in the real game."""

    def __init__(self, stage: Stage, actor):
        self.stage = stage
        self.stop = threading.Event()
        self.actor = actor

    def run(self) -> None:
        real = RealGame()
        game, mind = L.Game(), L.Mind(self.actor)
        try:
            real.start(lambda word: self.stage.show({"mode": "wait", "word": word}))
            last, new = 0.0, True
            for state in real.states(self.stop):
                now = state["match"]["time"]
                new = new or now < last  # the match clock went back: another match
                last = now
                game.look(state, new)
                if new:
                    mind.forget()
                new = False
                obs = game.seen()
                act, b = choose(mind, obs)
                real.answer(game.keys(act))
                brains = [None, None]
                brains[game.p] = b
                pieces = None if state.get("pieces") is None else L.board(game.a)
                self.stage.show({"mode": "play", "p": game.p, **scene(game.a), "brains": brains}, pieces)
        except Exception as e:  # shown on the page: there may be nobody at the console
            self.stage.show({"mode": "wait", "word": "Something broke"})
            print("play ended:", repr(e), flush=True)
        finally:
            real.close(everything=self.stop.is_set())


class Show:
    def __init__(self):
        self.stage = Stage()
        self.actor = L.load()
        self.lock = threading.Lock()
        self.job = None
        self.thread = None

    def begin(self, what) -> None:
        with self.lock:
            if self.job:
                self.job.stop.set()
                self.thread.join(20)
            try:
                self.actor = L.load()  # a run may have a newer one by now
            except Exception as e:  # just being replaced: the one before will do
                print("kept the brain before:", repr(e), flush=True)
            self.job = what(self.stage, self.actor)
            self.thread = threading.Thread(target=self._run, args=(self.job,), daemon=True)
            self.thread.start()

    def _run(self, job) -> None:
        job.run()
        if isinstance(job, Play) and not job.stop.is_set():  # the game was closed: back to watching
            threading.Thread(target=self.begin, args=(Watch,), daemon=True).start()

    def do(self, order: dict) -> None:
        if order.get("speed") in SPEEDS:
            self.stage.speed = order["speed"]
        if order.get("mode") == "watch":
            self.begin(Watch)
        elif order.get("mode") == "play" and not (isinstance(self.job, Play) and self.thread.is_alive()):
            self.begin(Play)


def words() -> str:
    return json.dumps({"names": W.names(), "moves": W.MOVES, "jump": W.JUMP, "capture": W.CAPTURE, "uses": W.USES, "yaws": W.YAWS,
                       "pitches": W.PITCHES, "items": W.ITEMS})


def handler(show: Show, port: int):
    own = {f"127.0.0.1:{port}", f"localhost:{port}"}

    class Handler(BaseHTTPRequestHandler):
        protocol_version = "HTTP/1.0"

        def log_message(self, *_):
            pass

        def send(self, kind: str, body: bytes) -> None:
            self.send_response(200)
            self.send_header("Content-Type", kind)
            self.send_header("Content-Length", str(len(body)))
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def allowed(self) -> bool:
            """Only this page may ask: another website open in the browser could too."""
            origin = self.headers.get("Origin", "")
            ok = self.headers.get("Host") in own and (not origin or origin.removeprefix("http://") in own)
            if not ok:
                self.send_error(403)
            return ok

        def do_GET(self):
            if not self.allowed():
                return
            if self.path == "/":
                self.send("text/html; charset=utf-8", (HERE / "page.html").read_bytes())
            elif self.path == "/font.ttf":
                self.send("font/ttf", FONT.read_bytes())
            elif self.path == "/words":
                self.send("application/json", words().encode())
            elif self.path == "/live":
                self.live()
            else:
                self.send_error(404)

        def live(self) -> None:
            self.send_response(200)
            self.send_header("Content-Type", "text/event-stream")
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            count, board = -1, -1
            try:
                while True:
                    count, board, text = show.stage.next(count, board)
                    self.wfile.write(f"data: {text}\n\n".encode())
                    self.wfile.flush()
            except OSError:
                pass  # the page was closed

        def do_POST(self):
            if not self.allowed():
                return
            if self.headers.get("Content-Type") != "application/json":
                self.send_error(415)
                return
            order = json.loads(self.rfile.read(min(int(self.headers.get("Content-Length", 0)), 1000)))
            show.do(order)
            self.send("application/json", b"{}")

    return Handler


class Server(ThreadingHTTPServer):
    allow_reuse_address = False  # on Windows it would share a port another program has
    daemon_threads = True


def runs_already(at: str) -> bool:
    try:
        with urllib.request.urlopen(at + "words", timeout=2) as r:
            return "pitches" in json.load(r)
    except (OSError, ValueError):
        return False


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--port", type=int, default=8791)
    p.add_argument("--play", action="store_true", help="straight into a game against it")
    p.add_argument("--quiet", action="store_true", help="don't open the browser")
    x = p.parse_args()
    torch.set_num_threads(2)
    at = f"http://localhost:{x.port}/"
    if runs_already(at):
        webbrowser.open(at)
        return
    show = Show()
    server = Server(("127.0.0.1", x.port), handler(show, x.port))
    show.begin(Play if x.play else Watch)
    print(f"The bot is at {at}  (close this window to stop)", flush=True)
    if not x.quiet:
        webbrowser.open(at)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        pass
    finally:
        show.job.stop.set()
        show.thread.join(10)


if __name__ == "__main__":
    main()
