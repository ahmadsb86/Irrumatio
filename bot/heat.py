"""Keeps the PC from cooking: reads MSI Afterburner's sensors and says how many threads the sim
may use. No reading means no work."""

import ctypes
import struct
import threading
import time

EASY, HOT, STOP = 78.0, 83.0, 88.0
FEWEST, MOST = 2, 6  # 10 were hardly faster and touched 88 C

_k = ctypes.windll.kernel32
_k.OpenFileMappingW.restype = _k.MapViewOfFile.restype = ctypes.c_void_p
_k.MapViewOfFile.argtypes = [ctypes.c_void_p, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_uint32, ctypes.c_size_t]
_k.UnmapViewOfFile.argtypes = _k.CloseHandle.argtypes = [ctypes.c_void_p]


def sensors() -> dict:
    """{'CPU temperature': ..., 'GPU temperature': ...}, empty when Afterburner isn't running."""
    h = _k.OpenFileMappingW(4, False, "MAHMSharedMemory")
    if not h:
        return {}
    at = _k.MapViewOfFile(h, 4, 0, 0, 0)
    try:
        if not at:
            return {}
        _, _, head, count, size = struct.unpack("<5I", ctypes.string_at(at, 20))
        out = {}
        for i in range(min(count, 512)):
            e = ctypes.string_at(at + head + i * size, 1304)
            name = e[:260].split(b"\0")[0].decode("latin1")
            if name in ("CPU temperature", "GPU temperature", "GPU1 temperature", "CPU usage"):
                out[name.replace("GPU1", "GPU")] = struct.unpack_from("<f", e, 1300)[0]
        return out
    finally:
        if at:
            _k.UnmapViewOfFile(at)
        _k.CloseHandle(h)


class Heat:
    def __init__(self, threads: int = 6):
        self.threads, self.now, self.peak, self.lost, self.hot = threads, {}, 0.0, 0, False
        self.read()
        threading.Thread(target=self._watch, daemon=True).start()

    def read(self) -> None:
        s = sensors()
        t = s.get("CPU temperature", 0.0)
        if not 5 < t < 120:
            self.lost += 1
            return
        self.lost, self.now = 0, s
        self.peak = max(self.peak, t)
        gpu = s.get("GPU temperature", 0.0)
        if t >= STOP or gpu >= STOP:
            self.hot, self.threads = True, FEWEST
        elif self.hot and t < EASY - 6 and gpu < HOT:
            self.hot = False
        elif t > HOT:
            self.threads = max(self.threads - 1, FEWEST)
        elif t < EASY:
            self.threads = min(self.threads + 1, MOST)

    def _watch(self) -> None:
        while True:
            time.sleep(2)
            self.read()

    def wait(self) -> float:
        """Holds the work while it is too hot or the reading is gone; returns the seconds lost."""
        t0 = time.time()
        while self.hot or self.lost >= 5:
            time.sleep(1)
        return time.time() - t0
