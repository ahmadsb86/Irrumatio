"""Opens the top-down sim viewer (viewer.html).

    python -m rl.viz --run NAME     replays recorded late in a strain run (runs/NAME/replays)
    python -m rl.viz --live         the bot's view during a real match (tools/play_vs_ai.ps1 -Vision)
    python -m rl.viz --showcase 3   whole bot-v-bot games (first to 7) played in the real game

Replays: the match JSONs are embedded into one HTML file next to them, which
opens in the browser and works offline. Live: a small local web server on
127.0.0.1 serves the viewer and /state, the last frame the game's bot wrote
(AiVision, --ai-vision=PATH), until Ctrl+C.
"""

import argparse
import http.server
import json
import webbrowser
from pathlib import Path

HERE = Path(__file__).resolve().parent
RUNS = HERE.parent.parent / "runs"
LIVE_FILE = RUNS / "live_vision.json"


def build(run: str) -> Path:
    folder = RUNS / run / "replays"
    files = sorted(folder.glob("match_*.json"))
    if not files:
        raise SystemExit(f"no replays in {folder}: they are recorded in the last --record-minutes of python -m rl.strain")
    return write_viewer([json.loads(f.read_text()) for f in files], folder)


def write_viewer(matches: list, folder: Path) -> Path:
    html = (HERE / "viewer.html").read_text(encoding="utf-8")
    data = json.dumps({"matches": matches}, separators=(",", ":")).replace("</", "<\\/")
    html = html.replace("<script>\n", f"<script>window.SIM_DATA = {data};</script>\n<script>\n", 1)
    out = folder / "viewer.html"
    out.write_text(html, encoding="utf-8")
    return out


def serve(port: int, state: Path) -> None:
    page = (HERE / "viewer.html").read_bytes()

    class Handler(http.server.BaseHTTPRequestHandler):
        def do_GET(self):
            if self.path.startswith("/state"):
                try:
                    body = state.read_bytes() or b"{}"
                    json.loads(body)  # skip a half-written file
                except (OSError, ValueError):
                    body = b"{}"
                kind = "application/json"
            else:
                body, kind = page, "text/html; charset=utf-8"
            self.send_response(200)
            self.send_header("Content-Type", kind)
            self.send_header("Cache-Control", "no-store")
            self.end_headers()
            self.wfile.write(body)

        def log_message(self, *args):
            pass

    srv = http.server.ThreadingHTTPServer(("127.0.0.1", port), Handler)
    url = f"http://127.0.0.1:{port}/?live"
    print(f"live bot view at {url} (reading {state}); Ctrl+C to stop", flush=True)
    webbrowser.open(url)
    try:
        srv.serve_forever()
    except KeyboardInterrupt:
        pass


def main() -> None:
    ap = argparse.ArgumentParser()
    ap.add_argument("--run", help="a strain run with recorded replays")
    ap.add_argument("--live", action="store_true")
    ap.add_argument("--port", type=int, default=8765)
    ap.add_argument("--state", default=str(LIVE_FILE), help="the file the game's bot writes (live mode)")
    ap.add_argument("--no-open", action="store_true")
    ap.add_argument("--showcase", type=int, default=0, help="play this many whole games in the real game")
    ap.add_argument("--to", type=int, default=7, help="showcase: points to win")
    ap.add_argument("--max-minutes", type=float, default=10.0, help="showcase: stop a game after this long")
    ap.add_argument("--policy", default="res://ai/macro_policy.json")
    a = ap.parse_args()
    if a.live:
        serve(a.port, Path(a.state))
        return
    if a.showcase:
        from . import showcase

        games = showcase.load(showcase.play(a.showcase, a.to, a.max_minutes, a.policy))
        if not games:
            raise SystemExit("no games recorded (see the bot logs: run tools\\play_vs_ai.ps1 to check the bot loads)")
        out = write_viewer(games, showcase.OUT)
        print(f"viewer: {out}")
        if not a.no_open:
            webbrowser.open(out.as_uri())
        return
    if not a.run:
        ap.error("give --run NAME or --live")
    out = build(a.run)
    print(f"viewer: {out}")
    if not a.no_open:
        webbrowser.open(out.as_uri())


if __name__ == "__main__":
    main()
