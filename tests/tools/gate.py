"""gate.py CYPRA [-j JOBS] [--seed S] [--size N] [--seconds T] [words]     every test that makes random programs, one after the other; each of them has found a fault that nobody would have looked for

Run it before a release. The programs are new ones each time: the seed is the number of the day, or S. N times as many programs with --size N (default 1: about 2,000 programs, an hour on six cores).
Prints one line for each tool with its own last words, and at the end which ones found something; what they print goes to gate_NAME.txt in the current folder. Words choose the tools whose names
contain one of them. Needs CPython 3.12, for random_numpy and random_arrays also NumPy."""
import concurrent.futures as cf, datetime, os, re, subprocess, sys, time
from pathlib import Path

HERE = Path(__file__).resolve().parent; STD = str(HERE.parents[1] / "std")
a = sys.argv[1:]
def option(name, default):
    if name not in a: return default
    i = a.index(name); v = a[i + 1]; del a[i:i + 2]; return v
jobs, seed, size, limit = int(option("-j", 4)), int(option("--seed", datetime.date.today().toordinal() * 10)), int(option("--size", 1)), int(option("--seconds", 1500))
if not a: sys.exit(__doc__)
C, words = str(Path(a[0]).resolve()), a[1:]
# name: (programs, how they are asked for). c: compiler, d: library, f: first seed, e: seed behind the last, n: how many, j: jobs of its own
TOOLS = {
    "random_hooks": (120, "c f n -j j --stress 0,3000"), "random_ahead": (60, "c f e -j j"), "random_boards": (30, "c f e"), "random_loops": (30, "c f e"), "random_pairs": (30, "c f e"), "random_numbers": (40, "c f e -j j"),
    "random_numbers2": (20, "c f e"), "random_rounds": (40, "c f e -j j"), "random_arrays": (30, "c f e -j j"), "random_numpy": (30, "c f e -j j"), "random_copies": (40, "c f e -j j"), "random_exits": (60, "c f e -j j"),
    "random_places": (40, "c f e -j j"), "random_parallel": (20, "c f e"), "random_called": (20, "c f n -j j"), "random_cores": (20, "c f n -j j"), "random_threads": (40, "c f n -j j"), "random_errors": (40, "f n -b c -d d -j j"),
    "random_pieces": (40, "f n -b c -d d -j j"), "random_scans": (40, "f n -b c -d d -j j"), "random_values": (40, "f n -b c -d d -j j"), "random_texts": (30, "f n -c c"), "random_lanes": (40, "--cypra c --count n --seed f -j j"),
    "random_names": (300, "c -n n -s f -j j"), "random_library": (2, "c -r n -s f"), "fuzz_filters": (20, "c -n n -s f -j j"), "fuzz_masks": (20, "c -n n -s f -j j"), "fuzz_wide": (20, "c -n n -s f -j j"), "fuzz_nothing": (200, "c -n n -s f"),
    "deep_unknown": (100, "c -n n -s f"),
}
def one(name):
    count, how = TOOLS[name]; n = count * size; put = {"c": C, "d": STD, "f": seed, "e": seed + n, "n": n, "j": 2}
    cmd = [sys.executable, str(HERE / f"{name}.py"), *(str(put.get(w, w)) for w in how.split())]; start = time.time()
    env = dict(os.environ, CYPRA_STD=STD, CYPRA=C, PYTHONIOENCODING="utf-8", PYTHONUTF8="1", CYPRA_STRICT="1")
    try: p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", env=env, stdin=subprocess.DEVNULL, timeout=limit); code, out = p.returncode, p.stdout + p.stderr
    except subprocess.TimeoutExpired as e: code, out = "time", (e.stdout or b"").decode("utf-8", "replace") if isinstance(e.stdout, bytes) else e.stdout or ""
    Path(f"gate_{name}.txt").write_text(" ".join(cmd) + "\n" + out, encoding="utf-8"); last = next((l.strip() for l in reversed(out.splitlines()) if l.strip()), "says nothing")
    # not every tool ends with a code: its words count as well
    found = code not in (0, "time") or bool(re.search(r"internal error|bug in Cypra|\bDIFF|^FAIL|[1-9]\d* (?:differ|wrong|failed|different)\b", out, re.M))
    return name, n, code, time.time() - start, last, found
names = [n for n in TOOLS if not words or any(w in n for w in words)]; bad = []; late = []
with cf.ThreadPoolExecutor(max(1, jobs // 2)) as pool:
    for f in cf.as_completed([pool.submit(one, n) for n in names]):
        name, n, code, t, last, found = f.result(); bad += [name] * found; late += [name] * (code == "time")
        print(f"{'FOUND' if found else 'late ' if code == 'time' else 'ok   '} {name:16} {n:4} programs {t:5.0f} s  {last[:170]}", flush=True)
print(f"{len(names) - len(bad)} of {len(names)} tools found nothing" + (f"; look at {' '.join(sorted(bad))}" if bad else "") + (f"; cut off by the time limit: {' '.join(sorted(late))}" if late else "")); sys.exit(bool(bad))
