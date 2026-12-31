"""Two bots in the real game, unseen: python -m bot.check_game --seconds 120

Host and client as people run them, only both played by the bot. Shows that it plays the real
game as it does the sim, where the two score every 20 seconds or so, and that answers come in time.
"""

import argparse
import json
import socket
import threading
import time

import numpy as np
import torch

from . import live as L
from . import play as P
from .names import USES


def think(door, name: str, actor, out: dict, until: list) -> None:
    line = door.accept()[0]
    line.setsockopt(socket.IPPROTO_TCP, socket.TCP_NODELAY, 1)
    game, mind, rest, last, new = L.Game(), L.Mind(actor), b"", 0.0, True
    took, uses, points, goals, seconds = [], np.zeros(22, int), None, [], []
    line.settimeout(20)
    try:
        while time.time() < until[0]:
            more = line.recv(1 << 20)
            if not more:
                break
            rest += more
            while b"\n" in rest:
                one, rest = rest.split(b"\n", 1)
                t = time.perf_counter()
                s = json.loads(one)
                now = s["match"]["time"]
                new = new or now < last
                last = now
                game.look(s, new)
                if new:
                    mind.forget()
                new = False
                obs = game.seen()
                act, _ = mind.choose(obs)
                line.sendall((json.dumps(game.keys(act)) + "\n").encode())
                took.append(time.perf_counter() - t)
                uses[act[3]] += 1
                seconds.append(s["seconds"])
                p = [s["me"]["points"], s["you"]["points"]]
                if points is not None and p[0] > points[0]:
                    goals.append(round(now, 1))
                points = p
    except OSError as e:
        print(name, "stopped:", e)
    out[name] = {"took": took, "uses": uses, "goals": goals, "seconds": seconds}
    line.close()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--seconds", type=float, default=120)
    x = p.parse_args()
    torch.set_num_threads(2)
    exe, port, actor = P.engine(), P.free_port(), L.load()
    real = P.RealGame()
    P.LOGS.mkdir(parents=True, exist_ok=True)
    if not (P.ROOT / ".godot" / "imported").exists():
        print("importing")
        real.run([exe, "--headless", "--path", str(P.ROOT), "--import"], "import").wait()
    out, until, threads = {}, [time.time() + x.seconds + 60], []
    for name, flag in (("host", "--host"), ("client", "--join")):
        door = socket.create_server(("127.0.0.1", 0))
        t = threading.Thread(target=think, args=(door, name, actor, out, until))
        t.start()
        threads.append(t)
        real.run([exe, "--headless", "--path", str(P.ROOT), "--", flag, f"--port={port}", f"--bot={door.getsockname()[1]}"], f"check_{name}")
        time.sleep(3)
    until[0] = time.time() + x.seconds
    for t in threads:
        t.join()
    real.close()
    for name, r in out.items():
        s = np.array(r["seconds"])
        print(f"{name}: {len(s)} choices, one every {s[1:].mean() * 1000:.0f} ms (longest {s[1:].max() * 1000:.0f}), thought {np.median(r['took']) * 1000:.1f} ms; "
              f"scored at {r['goals']} s of its matches")
        print("   used:", {USES[i]: int(n) for i, n in enumerate(r["uses"]) if n})


if __name__ == "__main__":
    main()
