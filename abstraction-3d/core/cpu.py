"""Same interface as gpu.Gpu, on the processor. The number of busy threads follows the processor's temperature
(read from MSI Afterburner): it grows until about 80 C, shrinks above 83 C, and stays at 8 when no reading is available."""
import ctypes as C, hashlib, mmap, pathlib, struct, subprocess, threading, time
import numpy as np
ROOT = pathlib.Path(__file__).resolve().parent.parent
def temperature():
    """Hottest processor sensor in C, or None."""
    try:
        m = mmap.mmap(-1, 32, "MAHMSharedMemory", access=mmap.ACCESS_READ); sig, _, hs, n, es = struct.unpack("<5I", m[:20]); m.close()
        if sig != 0x4D41484D: return None
        m = mmap.mmap(-1, hs + n * es, "MAHMSharedMemory", access=mmap.ACCESS_READ); best = None
        for i in range(n):
            e = m[hs + i * es:hs + (i + 1) * es]; name = e[:260].split(b"\0")[0].decode("latin1"); v = struct.unpack_from("<f", e, 1300)[0]
            if name.startswith("CPU") and "temperature" in name and 0 < v < 150: best = max(best or 0, v)
        m.close(); return best
    except Exception: return None
class Cpu:
    cpu = True; hottest = 0
    def __init__(self, mech="base", defs=()):
        names = [ROOT / "core" / f for f in ("cpu.cpp", "kernel.cu", "rules.h", "search.h", "hooks.h")] + [ROOT / "mech" / f"{mech}.h"]
        h = hashlib.sha1("\0".join([p.read_text(encoding="utf8") for p in names] + list(defs)).encode()).hexdigest()[:16]; d = ROOT / "runs/cache" / h; f = d / "cpu.dll"
        if not f.exists():
            d.mkdir(parents=True, exist_ok=True); (d / "mech.h").write_text(names[-1].read_text(encoding="utf8") + "".join("#define " + x.replace("=", " ", 1) + "\n" for x in defs), encoding="utf8")
            subprocess.run(["g++", "-O3", "-march=native", "-ffast-math", "-w", "-std=c++17", "-shared", "-static", f"-I{d}", f"-I{ROOT / 'core'}", str(names[0]), "-o", str(f)], check=True)
        self.d = C.CDLL(str(f)); self.mem = []; o = self.alloc(20); self.run("ksizes", 1, 1, o); self.S, self.R, self.N, self.P, self.F = np.frombuffer(self.get(o, 20), np.int32)
        self.limit = 8; self.d.set_limit(8)
    def alloc(self, n): b = np.empty(int(n) + 64, np.uint8); self.mem.append(b); return C.c_uint64((b.ctypes.data + 63) & ~63)
    def free(self): self.mem = []
    def put(self, p, b): b = bytes(b); C.memmove(p.value, b, len(b))
    def get(self, p, n): return C.string_at(p.value, int(n))
    def guard(self, stop):
        while not stop.wait(.5):
            t = temperature()
            if t is None: self.limit = 8
            else:
                Cpu.hottest = max(Cpu.hottest, t); self.limit = 1 if t >= 92 else max(2, self.limit - 2) if t > 83 else min(22, self.limit + 1) if t < 79 else self.limit
            self.d.set_limit(self.limit)
    def run(self, name, blocks, block, *args):
        a = [x if isinstance(x, C._SimpleCData) else C.c_int(int(x)) for x in args]; f = getattr(self.d, "run_" + name); f.restype = None
        if name != "krun": f(int(blocks) * int(block), *a); return
        stop = threading.Event(); g = threading.Thread(target=self.guard, args=(stop,), daemon=True); g.start()
        try: f(int(args[7]), *a)
        finally: stop.set(); g.join()
