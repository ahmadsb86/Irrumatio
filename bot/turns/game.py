"""A copy of the turn-based game's own file (branch turn-based, abstraction-turns/bot/game.py), so the teacher stays the same."""
"""The rules and the search (core/) on the graphics card, sharing PyTorch's memory. Compiled by what ships with PyTorch."""
import ctypes as C, hashlib, importlib.util, math, os, pathlib, subprocess
import torch

ROOT = pathlib.Path(__file__).resolve().parent
LIB = pathlib.Path(importlib.util.find_spec("torch").origin).parent / "lib"
STAY, HIT = 8, 9
CPU = os.environ.get("TURNS_ON") == "cpu"   # the page plays on the processor while the card trains
dev = torch.device("cpu" if CPU else "cuda")

def _ck(r, what=""):
    if r: raise RuntimeError(f"CUDA error {r} {what}")

def _compile():
    src, rules = (ROOT / "core/kernel.cu").read_text(), (ROOT / "core/rules.h").read_text()
    f = ROOT.parent.parent / "runs/cache" / (hashlib.sha1((src + rules).encode()).hexdigest()[:16] + ".cubin")
    if f.exists(): return f.read_bytes()
    os.environ["PATH"] = str(LIB) + os.pathsep + os.environ["PATH"]; os.add_dll_directory(str(LIB))
    C.CDLL(str(LIB / "nvrtc-builtins64_128.dll")); rtc = C.CDLL(str(LIB / "nvrtc64_120_0.dll")); prog = C.c_void_p()
    _ck(rtc.nvrtcCreateProgram(C.byref(prog), src.encode(), b"kernel.cu", 1, (C.c_char_p * 1)(rules.encode()), (C.c_char_p * 1)(b"rules.h")))
    o = ["--gpu-architecture=sm_86", "-std=c++17", "--use_fast_math"]
    r = rtc.nvrtcCompileProgram(prog, len(o), (C.c_char_p * len(o))(*[x.encode() for x in o])); n = C.c_size_t()
    rtc.nvrtcGetProgramLogSize(prog, C.byref(n)); log = C.create_string_buffer(n.value); rtc.nvrtcGetProgramLog(prog, log)
    if r: raise RuntimeError(log.value.decode())
    _ck(rtc.nvrtcGetCUBINSize(prog, C.byref(n))); b = C.create_string_buffer(n.value); _ck(rtc.nvrtcGetCUBIN(prog, b))
    f.parent.mkdir(parents=True, exist_ok=True); f.write_bytes(b.raw); return b.raw

def _dll():
    src = (ROOT / "core/kernel.cu").read_text() + (ROOT / "core/rules.h").read_text()
    f = ROOT / "rules.dll"; mark = f.with_suffix(".txt"); h = hashlib.sha1(src.encode()).hexdigest()
    if not f.exists() or mark.read_text() != h:
        gcc = pathlib.Path("C:/msys64/ucrt64/bin"); env = dict(os.environ, PATH=str(gcc) + os.pathsep + os.environ["PATH"])
        subprocess.run(["g++", "-O3", "-march=x86-64-v3", "-ffast-math", "-std=c++17", "-shared", "-static", "-x", "c++", str(ROOT / "core/kernel.cu"), "-o", str(f)], check=True, env=env, executable=str(gcc / "g++.exe")); mark.write_text(h)
    return C.CDLL(str(f))

_mod, _fn, _seed = C.c_void_p(), {}, [int.from_bytes(os.urandom(3), "little")]
if CPU: _host = _dll(); _at = C.c_int.in_dll(_host, "threadIdx")
else:
    torch.zeros(1, device=dev)  # PyTorch makes the card's context; the kernels join it
    _cu = C.CDLL("nvcuda.dll"); _ck(_cu.cuModuleLoadData(C.byref(_mod), _compile()), "load")

def run(name, n, *args):
    a = [C.c_uint64(x.data_ptr()) if torch.is_tensor(x) else C.c_uint64(0) if x is None else C.c_float(x) if isinstance(x, float) else C.c_uint32(x & 0xffffffff) for x in args]
    if CPU:
        f = getattr(_host, name); f.restype = None
        for g in range(n): _at.value = g; f(*a)
        return
    if name not in _fn:
        f = C.c_void_p(); _ck(_cu.cuModuleGetFunction(C.byref(f), _mod, name.encode()), name); _fn[name] = f
    pa = (C.c_void_p * len(a))(*[C.cast(C.pointer(x), C.c_void_p) for x in a])
    _ck(_cu.cuLaunchKernel(_fn[name], (n + 63) // 64, 1, 1, 64, 1, 1, 0, None, pa, None), name)

def seed():
    _seed[0] = (_seed[0] * 1103515245 + 12345) & 0x7fffffff; return _seed[0]

def new(*shape, t=torch.float32): return torch.zeros(shape, dtype=t, device=dev)

_o = new(17, t=torch.int32); run("k_sizes", 1, _o)
SIZE, NODE, ACTS, PLANES, L, W, SCORE, TURN, T, FALLS, FLAGS, DONE, SEEN, SET, SETS, OWN, BRICKS = _o.tolist()

def start(n, sets=None, wild=0):
    """sets: versions.sets(...), one row a game, or one row for all."""
    from . import versions
    if sets is None: sets = versions.sets("base")
    sets = sets.to(dev).byte().expand(n, SETS).contiguous(); s = new(n, SIZE, t=torch.uint8); run("k_init", n, n, s, sets, seed(), wild); return s
def encode(s): o = torch.empty((len(s), SEEN), dtype=torch.uint8, device=dev); run("k_encode", len(s), len(s), s, o); return o
def legal(s): o = new(len(s), ACTS, t=torch.uint8); run("k_legal", len(s), len(s), s, o); return o.bool()
def script(s): o = new(len(s), t=torch.int32); run("k_script", len(s), len(s), s, o, seed()); return o
def play(s, act, again=True, wild=0, coin=None):
    """Plays on `s` itself. Returns what happened (1 the mover captured, 2 the other, 3 a draw) and whether the turn passed."""
    n = len(s); r, f = new(n, t=torch.uint8), new(n, t=torch.uint8); run("k_play", n, n, s, act.int().contiguous(), r, f, seed(), wild if again else -1, coin); return r, f.bool()

def _plan(m, n):  # sequential halving: how often the move tried in each look was tried before
    if m <= 1: return list(range(n))
    seq, seen, k, rounds = [], [0] * m, m, math.ceil(math.log2(m))
    while len(seq) < n:
        for _ in range(max(1, n // (rounds * k))):
            seq += seen[:k]; seen[:k] = [x + 1 for x in seen[:k]]
        k = max(2, k // 2)
    return seq[:n]

class Search:
    """Gumbel AlphaZero: `sims` looks a move, all games and the net in one batch. A toss is two branches worth half each."""
    def __init__(self, n, sims, tries=8, gamma=.995, scale=.5):
        self.n, self.sims, self.tries, self.gamma, self.scale = n, sims, tries, gamma, scale
        self.tree = torch.empty((n, sims + 1, NODE), dtype=torch.uint8, device=dev)
        self.plan = torch.tensor([_plan(m, sims) for m in range(tries + 1)], dtype=torch.int32, device=dev)
        self.leaf, self.x, self.gum = new(n, t=torch.int32), torch.empty((n, SEEN), dtype=torch.uint8, device=dev), new(n, ACTS)
    @torch.no_grad()
    def __call__(self, net, s, noise=1., visits=None, ban=None):
        n, N = len(s), self.sims + 1
        run("k_open", n, n, N, self.tree, s); lo, v = net(encode(s)); lo, v = lo.float().contiguous(), v.float().contiguous()
        run("k_root", n, n, N, self.tree, lo, v, self.gum, float(noise), seed(), ban)
        for i in range(self.sims):
            run("k_select", n, n, N, self.tree, self.gum, self.plan, self.tries, self.sims, i, float(self.scale), float(self.gamma), self.leaf, self.x, seed())
            lo, v = net(self.x[:n]); lo, v = lo.float().contiguous(), v.float().contiguous()
            run("k_back", n, n, N, self.tree, self.leaf, lo, v)
        pi, act, val = new(n, ACTS), new(n, t=torch.int32), new(n)
        run("k_done", n, n, N, self.tree, self.gum, float(self.scale), pi, act, val, visits)
        return pi, act, val
