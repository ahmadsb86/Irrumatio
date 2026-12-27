"""Runs core/kernel.cu on the graphics card with the compiler that ships with PyTorch (nothing to install)."""
import ctypes as C, glob, hashlib, importlib.util, os, pathlib
import numpy as np
ROOT = pathlib.Path(__file__).resolve().parent.parent
LIB = pathlib.Path(importlib.util.find_spec("torch").origin).parent / "lib"
os.add_dll_directory(str(LIB))
_rtc = _cu = None
def _load():
    global _rtc, _cu
    if _cu: return
    os.environ["PATH"] = str(LIB) + os.pathsep + os.environ["PATH"]; C.CDLL(str(LIB / "nvrtc-builtins64_128.dll"))
    _rtc = C.CDLL(str(LIB / "nvrtc64_120_0.dll")); _cu = C.CDLL("nvcuda.dll")
def _ck(r, what=""):
    if r: raise RuntimeError(f"CUDA error {r} {what}")
def compile_ptx(mech="base", defs=()):
    _load()
    src = (ROOT / "core/kernel.cu").read_text(); names = {}
    for f in ("rules.h", "search.h"): names[f] = (ROOT / "core" / f).read_text()
    names["mech.h"] = (ROOT / "mech" / f"{mech}.h").read_text()
    if mech != "base": names["base.h"] = (ROOT / "mech/base.h").read_text()
    opts = ["--gpu-architecture=sm_86", "-std=c++17", "--use_fast_math"] + [f"-D{d}" for d in defs]
    h = hashlib.sha1("\0".join([src, *names.values(), *opts]).encode()).hexdigest()[:16]
    cache = ROOT / "runs/cache"; cache.mkdir(parents=True, exist_ok=True); f = cache / f"{h}.cubin"
    if f.exists(): return f.read_bytes()
    prog = C.c_void_p(); n = len(names)
    hs = (C.c_char_p * n)(*[v.encode() for v in names.values()]); hn = (C.c_char_p * n)(*[k.encode() for k in names])
    _ck(_rtc.nvrtcCreateProgram(C.byref(prog), src.encode(), b"kernel.cu", n, hs, hn))
    o = (C.c_char_p * len(opts))(*[x.encode() for x in opts]); r = _rtc.nvrtcCompileProgram(prog, len(opts), o)
    sz = C.c_size_t(); _rtc.nvrtcGetProgramLogSize(prog, C.byref(sz)); log = C.create_string_buffer(sz.value); _rtc.nvrtcGetProgramLog(prog, log)
    if r: raise RuntimeError(log.value.decode())
    _ck(_rtc.nvrtcGetCUBINSize(prog, C.byref(sz))); b = C.create_string_buffer(sz.value); _ck(_rtc.nvrtcGetCUBIN(prog, b)); f.write_bytes(b.raw); return b.raw
class Gpu:
    def __init__(self, mech="base", defs=()):
        _load(); _ck(_cu.cuInit(0)); d = C.c_int(); _cu.cuDeviceGet(C.byref(d), 0); self.ctx = C.c_void_p()
        _ck(_cu.cuCtxCreate_v2(C.byref(self.ctx), 4, d)); self.mod = C.c_void_p(); _ck(_cu.cuModuleLoadData(C.byref(self.mod), compile_ptx(mech, defs)), "load"); self.fn = {}; self.mem = []
        o = self.alloc(16); self.run("ksizes", 1, 1, o); self.S, self.R, self.N, self.P = np.frombuffer(self.get(o, 16), np.int32)
    def alloc(self, n):
        p = C.c_uint64(); _ck(_cu.cuMemAlloc_v2(C.byref(p), C.c_size_t(int(n))), f"alloc {n/1e9:.2f} GB"); self.mem.append(p.value); return p
    def free(self):
        for m in self.mem: _cu.cuMemFree_v2(C.c_uint64(m))
        self.mem = []
    def close(self): self.free(); _cu.cuCtxDestroy_v2(self.ctx)
    def put(self, p, b): b = bytes(b); _ck(_cu.cuMemcpyHtoD_v2(p, b, C.c_size_t(len(b))))
    def get(self, p, n): b = C.create_string_buffer(int(n)); _ck(_cu.cuMemcpyDtoH_v2(b, p, C.c_size_t(int(n)))); return b.raw
    def run(self, name, blocks, block, *args):
        if name not in self.fn: f = C.c_void_p(); _ck(_cu.cuModuleGetFunction(C.byref(f), self.mod, name.encode()), name); self.fn[name] = f
        a = [x if isinstance(x, C._SimpleCData) else C.c_float(x) if isinstance(x, float) else C.c_int(int(x)) for x in args]
        pa = (C.c_void_p * len(a))(*[C.cast(C.pointer(x), C.c_void_p) for x in a])
        _ck(_cu.cuLaunchKernel(self.fn[name], int(blocks), 1, 1, int(block), 1, 1, 0, None, pa, None), name); _ck(_cu.cuCtxSynchronize(), name)
