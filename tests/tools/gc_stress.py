#!/usr/bin/env python3
"""Runs programs with a collection at every allocation and compares with an ordinary run: a difference is a reference that the collector did not see.
Usage: python tests/tools/gc_stress.py [--cypra PATH] [-j N] [--limit SECONDS] [--log FILE] [--units] [words of file names ...]
Without words: tests/lang, tests/regress and tests/std. A program that does not end in time runs again with fewer collections (CY_GC_STRESS=256, then 4096)."""
import concurrent.futures as cf, os, subprocess, sys, time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
args = sys.argv[1:]
def option(name, default):
    if name not in args: return default
    i = args.index(name); v = args[i + 1]; del args[i:i + 2]; return v
cypra = str(Path(option("--cypra", os.environ.get("CYPRA", str(ROOT / "build/bin" / ("cypra.exe" if os.name == "nt" else "cypra"))))).resolve())
jobs, limit, log = int(option("-j", 4)), float(option("--limit", 600)), option("--log", "")
units = "--units" in args
words = [a for a in args if not a.startswith("--")]
env = dict(os.environ, CYPRA_STD=str(ROOT / "std"), PYTHONIOENCODING="utf-8", NO_COLOR="1", CYPRA_WINDOW="hidden", CYPRA_AUDIO="off", **({"CYPRA_UNITS": "2"} if units else {}))
quiet = {"creationflags": 0x4000 | 0x08000000} if os.name == "nt" else {"start_new_session": True}  # low priority, no window

def run(p, stress, seconds):
    e = dict(env, **({"CY_GC_STRESS": str(stress)} if stress else {}))
    q = subprocess.Popen([cypra, "test" if p.parent.name == "std" else "run", p.name], cwd=p.parent, env=e, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, **quiet)
    try: out = q.communicate(timeout=seconds)[0]
    except subprocess.TimeoutExpired:
        if os.name == "nt": subprocess.run(["taskkill", "/T", "/F", "/PID", str(q.pid)], capture_output=True)
        else: os.killpg(q.pid, 9)
        q.communicate()
        return "timeout", ""
    return q.returncode, "\n".join(l for l in out.decode("utf-8", "replace").replace("\r", "").split("\n") if "preparing the runtime" not in l)

def one(p):
    want = run(p, 0, 900)
    if want[0] == "timeout": return p, "", "the ordinary run does not end"
    for n in (1, 256, 4096):
        t = time.time(); got = run(p, n, limit)
        if got[0] != "timeout": break
    took = f"{n}: {time.time() - t:.0f} s"
    if got == want: return p, took, None
    if got[0] == "timeout": return p, took, "too slow also with 4096"
    if run(p, 0, 900) != want: return p, took, "differs from run to run"
    a, b = want[1].split("\n"), got[1].split("\n"); k = next((i for i in range(min(len(a), len(b))) if a[i] != b[i]), min(len(a), len(b)))
    return p, took, f"exit {want[0]} and {got[0]}, line {k + 1}\n      ordinary: {a[k:k+1]}\n      stress:   {b[k:k+3]}\n      last:     {b[-3:]}"

files = [p for d in ("lang", "regress", "std") for p in sorted((ROOT / "tests" / d).glob("test_*.cyp" if d == "std" else "*.cyp")) if not p.name.startswith("_")]
files = [p for p in files if not words or any(w in p.relative_to(ROOT).as_posix() for w in words)]
out = open(log, "a", encoding="utf-8") if log else sys.stdout
start, bad = time.time(), 0
with cf.ThreadPoolExecutor(jobs) as pool:
    for f in cf.as_completed([pool.submit(one, p) for p in files]):
        p, took, problem = f.result(); bad += problem is not None
        print(("FAIL " if problem else "ok   ") + p.relative_to(ROOT).as_posix() + f" ({took})" + (": " + problem if problem else ""), file=out, flush=True)
print(f"{len(files) - bad} of {len(files)} the same in {time.time() - start:.0f} s", file=out, flush=True)
sys.exit(bad > 0)
