"""soak.py CYPRA [-t SECONDS] [-j JOBS] [--cores] [words]     lets the programs of tests/soak run side by side for a while (default 600 seconds, 30 for the short form) and watches them
from outside: each has to end by itself, say nothing but its number of rounds, and need as much memory, handles and threads at the end as after the first fifth of its time.
One line for each program: rounds, memory (highest value, MB) in the second fifth and in the last one, handles, threads."""
import ctypes, os, re, subprocess, sys, tempfile, threading, time
from pathlib import Path
WIN = os.name == "nt"; HERE = Path(__file__).resolve().parent.parent / "soak"
if WIN:
    from ctypes import wintypes as W
    K = ctypes.WinDLL("kernel32"); PS = ctypes.WinDLL("psapi")
    class Mem(ctypes.Structure): _fields_ = [("cb", W.DWORD), ("faults", W.DWORD)] + [(n, ctypes.c_size_t) for n in ("peak", "now", "a", "b", "c", "d", "page", "peak_page", "private")]
    PS.GetProcessMemoryInfo.argtypes = [W.HANDLE, ctypes.c_void_p, W.DWORD]; K.GetProcessHandleCount.argtypes = [W.HANDLE, ctypes.POINTER(W.DWORD)]
    def look(p):
        """MB of memory that only this process has, open handles, threads (part of the handles here)"""
        m, n, h = Mem(), W.DWORD(), int(p._handle); m.cb = ctypes.sizeof(m)
        return (m.private / 1e6, n.value, 0) if PS.GetProcessMemoryInfo(h, ctypes.byref(m), m.cb) and K.GetProcessHandleCount(h, ctypes.byref(n)) else None
else:
    def look(p):
        try:
            s = Path(f"/proc/{p.pid}/status").read_text(); rss = sum(int(re.search(rf"{k}:\s+(\d+)", s)[1]) for k in ("RssAnon", "VmSwap"))
            return rss / 1e3, len(os.listdir(f"/proc/{p.pid}/fd")), int(re.search(r"Threads:\s+(\d+)", s)[1])
        except (OSError, TypeError): return None
def watch(exe, name, seconds, folder):
    env = dict(os.environ, SOAK=str(seconds), CYPRA_WINDOW="hidden"); t0 = time.time(); seen = []
    p = subprocess.Popen([str(exe)], cwd=folder, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, encoding="utf-8", errors="replace")
    got = []; r = threading.Thread(target=lambda: got.append(p.stdout.read()), daemon=True); r.start()
    while p.poll() is None and time.time() - t0 < seconds * 1.2 + 60:
        x = look(p)
        if x and p.poll() is None: seen.append((time.time() - t0, *x))
        time.sleep(min(0.25, seconds / 200))
    hangs = p.poll() is None
    if hangs: p.kill(); p.wait()
    r.join(10); out = "".join(got).strip(); bad = []
    if hangs: bad.append("DOES NOT END")
    elif p.returncode: bad.append(f"exit {p.returncode}")
    m = re.fullmatch(r"rounds (\d+)", out)
    if not m: bad.append(f"says {out[-400:]!r}")
    first = [x for x in seen if seconds * 0.2 <= x[0] < seconds * 0.4]; last = [x for x in seen if seconds * 0.8 <= x[0] < seconds]
    if first and last:
        a, b = ([max(x[k] for x in v) for k in (1, 2, 3)] for v in (first, last))
        # in a short run the heaps of several threads are still finding their size
        more, extra = (1.08, 4) if seconds >= 300 else (1.4, 16)
        if b[0] > a[0] * more + extra: bad.append("MEMORY GROWS")
        # forgotten processes and sockets are collected from 32 on: a short run may still be on its way there
        if b[1] > a[1] * 1.1 + (12 if seconds >= 300 else 80): bad.append("HANDLES GROW")
        if b[2] > a[2] * 1.2 + 8: bad.append("THREADS GROW")
        text = f"{int(m[1]) if m else 0:8} rounds  {a[0]:7.1f} MB, at the end {b[0]:7.1f}   handles {a[1]:4} {b[1]:4}   threads {a[2]:3} {b[2]:3}"
    else: bad.append("too short to see something"); text = ""
    print(f"{'BAD ' if bad else 'ok  '} {name:11} {text}   {', '.join(bad)}", flush=True)
    if bad: (Path(tempfile.gettempdir()) / f"soak_{name}.txt").write_text("\n".join(" ".join(f"{v:.1f}" for v in x) for x in seen))
    return not bad
def main():
    a = sys.argv[1:]; seconds, jobs = 600.0, 6; more = []
    if "-t" in a: i = a.index("-t"); seconds = float(a[i + 1]); del a[i:i + 2]
    if "-j" in a: i = a.index("-j"); jobs = int(a[i + 1]); del a[i:i + 2]
    if "--cores" in a: a.remove("--cores"); more = ["--cores"]
    if not a: sys.exit(__doc__)
    cypra, words = str(Path(a[0]).resolve()), a[1:]
    fs = [f for f in sorted(HERE.glob("*.cyp")) if (not words or any(w in f.stem for w in words)) and (WIN or not f.read_text(encoding="utf-8").startswith("# windows only"))]
    good = []; gate = threading.Semaphore(jobs)
    with tempfile.TemporaryDirectory(prefix="soak", ignore_cleanup_errors=True) as d:
        def one(f):
            with gate:
                exe = Path(d) / (f.stem + (".exe" if WIN else "")); r = subprocess.run([cypra, "build", *more, str(f), "-o", str(exe)], capture_output=True, text=True, encoding="utf-8", errors="replace")
                if r.returncode: print(f"BAD  {f.stem:11} not built: {r.stderr[-500:]}", flush=True); return
                if watch(exe, f.stem, seconds, d): good.append(f)
        ts = [threading.Thread(target=one, args=(f,)) for f in fs]; [t.start() for t in ts]; [t.join() for t in ts]
    print(f"{len(good)} of {len(fs)} programs held for {seconds:.0f} seconds"); sys.exit(len(good) != len(fs))
if __name__ == "__main__": main()
