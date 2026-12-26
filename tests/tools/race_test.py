"""race_test.py CYPRA [-j JOBS] [-n RUNS] [--address] [words]     Linux: runs programs with threads under gcc's thread sanitizer (without address randomisation, or it does not start; or the address and undefined-behaviour sanitizers) and
prints every kind of report once. The programs: those of ends_test.py, and all tests of tests/lang and tests/std that use spawn, channels, parallel for or --cores."""
import collections, concurrent.futures as cf, os, re, subprocess, sys, tempfile
from pathlib import Path
import ends_test as E
ROOT = Path(__file__).resolve().parents[2]; RT = ROOT / "runtime"
FLAGS = "-O1 -g -std=gnu17 -w -fno-math-errno -ffp-contract=off -fno-omit-frame-pointer".split()
# not under the sanitizer: a full stack (too_deep ..., and the nested lists of test_json) ends in its own machinery; no memory for 2**45 elements is an error of its own there
SKIP = ("too_deep", "test_json", "no_memory", "daemons", "asyncio", "a_thousand", "ctrl_c", "reader_goes", "test_gpu", "test_moderngl", "test_pygame")
a = sys.argv[1:]; address = "--address" in a
if address: a.remove("--address")
def opt(n, d):
    if n in a: i = a.index(n); v = int(a[i + 1]); del a[i:i + 2]; return v
    return d
jobs, runs = opt("-j", 2), opt("-n", 3)
if not a: sys.exit(__doc__)
cypra, words = str(Path(a[0]).resolve()), a[1:]; SAN = ["-fsanitize=address,undefined", "-fno-sanitize=alignment"] if address else ["-fsanitize=thread"]
env = dict(os.environ, TSAN_OPTIONS="halt_on_error=0 exitcode=0 history_size=4 report_signal_unsafe=0", ASAN_OPTIONS="detect_leaks=0:detect_stack_use_after_return=0:handle_segv=1", UBSAN_OPTIONS="print_stacktrace=1", CYPRA_THREADS="4", CYPRA_STD=os.environ.get("CYPRA_STD", str(ROOT / "std")))
def runtime(d):
    def one(f): o = Path(d) / f"rt_{f.stem}.o"; r = subprocess.run(["gcc", *FLAGS, *SAN, "-DCY_MT", "-I", str(RT), "-c", str(f), "-o", str(o)], capture_output=True, text=True); return o, r
    out = list(cf.ThreadPoolExecutor(jobs).map(one, [f for f in RT.glob("*.c") if f.stem not in ("pybridge",)])); bad = [r.stderr[:500] for _, r in out if r.returncode]
    if bad: sys.exit("the runtime does not compile: " + bad[0])
    return [str(o) for o, _ in out]
def kinds(text):
    c = collections.Counter()
    for m in re.finditer(r"SUMMARY: \w+Sanitizer: (.*)|(\S+): runtime error: (.*)", text): c[re.sub(r"0x[0-9a-f]+|/\S*/", "", (m[1] or f"{m[2]} {m[3]}"))[:200]] += 1
    return c
def shorter(t):
    out, k = [], 0   # of every stack the first eight lines
    for l in t.split("\n==")[0].split("\n"):
        k = k + 1 if re.match(r"\s+#\d+ ", l) else 0
        if k <= 8 and l.strip(): out.append(re.sub(r" \(\S+\+0x[0-9a-f]+\)( \(BuildId.*)?|/\S*/", "", l))
    return "\n".join(out[:60])
def main():
    todo = [(n, None) for n in E.P if not any(s in n for s in SKIP)] + [(f.stem, f) for d in ("tests/lang", "tests/std", "tests/regress") for f in sorted((ROOT / d).glob("*.cyp")) if re.search(r"\bspawn \w|\bparallel (for|\[)|Channel\[|cores", f.read_text(encoding="utf-8") + f.name)]
    todo = [t for t in todo if (not words or any(w in t[0] for w in words)) and not any(s in t[0] for s in SKIP)]; bad = 0
    with tempfile.TemporaryDirectory(prefix="race") as d:
        objs = runtime(d)
        def one(t):
            n, f = t; exe = Path(d) / n; cwd = Path(d)
            if f is None: f = exe.with_suffix(".cyp"); f.write_text(E.P[n][0], encoding="utf-8")
            else: cwd = f.parent
            more = ["--cores"] if "cores" in n else []
            c = subprocess.run([cypra, "test" if f.parent.name == "std" else "run", *more, "--emit-c", str(f)], cwd=cwd, capture_output=True, env=env)
            if c.returncode: return n, "refused", {} # a test for a message of the compiler
            if b"#define CY_MT 1" not in c.stdout: return n, "refused", {} # one thread only
            exe.with_suffix(".c").write_bytes(c.stdout)
            r = subprocess.run(["gcc", *FLAGS, *SAN, "-I", str(RT), "-I", str(ROOT), "-I", str(ROOT / "std"), "-I", str(cwd), str(exe.with_suffix(".c")), *objs, "-o", str(exe), "-lm", "-lpthread", "-ldl"], capture_output=True, text=True)
            exe.with_suffix(".c").unlink()
            if r.returncode: return n, "not compiled: " + r.stderr[-400:], {}
            seen = collections.Counter(); first = ""; end = ""
            for k in range(runs):
                e = dict(env, ENDS_FILE=str(exe) + f"_{k}_", **({"CY_SHARE": "2"} if more else {}))
                try: p = subprocess.run(["setarch", "-R", str(exe)], cwd=cwd, env=e, stdin=subprocess.DEVNULL, capture_output=True, timeout=600)
                except subprocess.TimeoutExpired as x: end = f"does not end after 600 s {(x.stderr or b'')[-300:]!r}"; break
                t = p.stderr.decode("utf-8", "replace"); s = kinds(t); seen += s
                if s and not first: i = t.find("WARNING: Thread") if "WARNING: Thread" in t else max(t.find("ERROR: Addr"), t.find("runtime error") - 100, 0); first = shorter(t[i:i + 60000])
                if p.returncode < 0: end = f"signal {-p.returncode}"
                elif "FATAL: " in t: end = t[t.index("FATAL: "):][:200]
                elif not p.stdout and p.returncode: end = f"nothing printed, exit {p.returncode}: {t[-300:]}"
            exe.unlink(); return n, end, (seen, first)
        total = collections.Counter()
        for n, end, s in cf.ThreadPoolExecutor(jobs).map(one, todo):
            if s and s[0]:
                bad += 1; new = [k for k in s[0] if k not in total]; total += s[0]; print(f"FAIL {n} {end}\n" + "\n".join(f"      {v} x {k}" for k, v in s[0].items()), flush=True)
                if new: print(s[1], flush=True)
            elif end == "refused": pass
            elif end: bad += 1; print(f"FAIL {n} {end}", flush=True)
            else: print(f"ok   {n}", flush=True)
    print(f"{len(todo) - bad} of {len(todo)} without a report"); sys.exit(bad > 0)
if __name__ == "__main__": main()
