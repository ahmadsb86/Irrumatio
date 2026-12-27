"""The web page: python tools/serve.py, then http://localhost:8765. Rules and bots are the compiled C++ ones."""
import base64, ctypes as C, http.server, json, pathlib, random, subprocess, sys, time
ROOT = pathlib.Path(__file__).resolve().parent.parent; PORT = int(sys.argv[1]) if len(sys.argv) > 1 else 8765
def build(mech):
    d = ROOT / "runs/cache" / f"cpu_{mech}"; d.mkdir(parents=True, exist_ok=True); src = [*(ROOT / "core").glob("*.[hc]*"), *(ROOT / "mech").glob("*.h")]; stamp = int(max(f.stat().st_mtime for f in src)); out = d / f"rules_{stamp}.dll"
    if not out.exists():
        (d / "mech.h").write_text((ROOT / "mech" / f"{mech}.h").read_text())
        subprocess.run(["g++", "-O3", "-march=native", "-std=c++17", "-shared", "-static", f"-I{d}", f"-I{ROOT/'core'}", f"-I{ROOT/'mech'}", str(ROOT / "core/api.cpp"), "-o", str(out)], check=True)
    l = C.CDLL(str(out)); l.api_bot.restype = C.c_uint64; l.api_bot.argtypes = [C.c_char_p, C.c_int, C.c_int, C.c_int, C.c_uint32]
    l.api_turn.argtypes = [C.c_char_p, C.c_uint64, C.c_uint64, C.c_float, C.POINTER(C.c_uint32)]; l.api_preview.argtypes = [C.c_char_p, C.c_int, C.c_uint64]; return l
LIBS = {}
def long(m): return next((int(l.split()[2]) for l in (ROOT / 'mech' / f'{m}.h').read_text(encoding='utf8').splitlines() if l.startswith('#define L ')), 17)   # map length
def lib(m): m = m if (ROOT / "mech" / f"{m}.h").exists() and m.replace("-", "_").isidentifier() else "base"; LIBS[m] = LIBS.get(m) or build(m); return LIBS[m]
seed = lambda: random.getrandbits(32)
class H(http.server.BaseHTTPRequestHandler):
    protocol_version = "HTTP/1.0"
    def log_message(s, *a): pass
    def out(s, b, t="application/json"): s.send_response(200); s.send_header("Content-Type", t); s.send_header("Cache-Control", "no-store"); s.end_headers(); s.wfile.write(b)
    def do_GET(s):
        f = {"/": "index.html", "/app.js": "app.js", "/style.css": "style.css"}.get(s.path.split("?")[0])
        if s.path == "/rules": return s.out(json.dumps([[m.stem, m.read_text(encoding="utf8").splitlines()[0][3:], long(m.stem)] for m in sorted((ROOT / "mech").glob("*.h"), key=lambda m: (m.stem != "base", m.stem))]).encode())
        if not f: return s.send_error(404)
        s.out((ROOT / "web" / f).read_bytes(), {"html": "text/html", "js": "text/javascript", "css": "text/css"}[f.split(".")[-1]] + "; charset=utf-8")
    def do_POST(s):
        if s.headers.get("Origin") not in (None, f"http://localhost:{PORT}", f"http://127.0.0.1:{PORT}"): return s.send_error(403)
        q = json.loads(s.rfile.read(int(s.headers["Content-Length"]))); l = lib(q.get("mech", "base")); n = l.api_size(); st = C.create_string_buffer(n); enc = lambda: base64.b64encode(st.raw).decode()
        if "state" in q: st.raw = base64.b64decode(q["state"])[:n].ljust(n, b"\0")
        else: l.api_init(st)
        sims = min(int(q.get("sims", 400)), 16000); hor = int(q.get("hor", 4)); sd = C.c_uint32(seed())
        if s.path == "/new": return s.out(json.dumps(dict(state=enc())).encode())
        if s.path == "/preview": l.api_preview(st, 0, int(q["act"])); return s.out(json.dumps(dict(state=enc())).encode())
        if s.path == "/turn":
            t = time.perf_counter(); b = l.api_bot(st, 1, sims, hor, seed()); ms = (time.perf_counter() - t) * 1e3; e = l.api_turn(st, int(q["act"]), b, .5, C.byref(sd)); return s.out(json.dumps(dict(state=enc(), ev=e, ms=round(ms))).encode())
        if s.path == "/match":     # streamed a turn at a time, so watching starts at once
            s.send_response(200); s.send_header("Content-Type", "application/x-ndjson"); s.end_headers(); e = 0
            try:
                for _ in range(900):
                    s.wfile.write((json.dumps(dict(state=enc(), ev=e)) + "\n").encode()); s.wfile.flush()
                    if st.raw[44 * long(q.get('mech', 'base')) + 20]: break
                    e = l.api_turn(st, l.api_bot(st, 0, sims, hor, seed()), l.api_bot(st, 1, sims, hor, seed()), .5, C.byref(sd))
            except OSError: pass
            return
        s.send_error(404)
if __name__ == "__main__": lib("base"); print(f"http://localhost:{PORT}", flush=True); http.server.ThreadingHTTPServer(("127.0.0.1", PORT), H).serve_forever()
