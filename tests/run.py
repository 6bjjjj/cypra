"""Runs the Cypra test suite. Usage: python tests/run.py [filter ...] [--update] [--native] [--cores] [-j N] [--cypra PATH] [--part K/N]

  lang/py_*.cyp      must print exactly what Python prints; the same for lang/py_*.py
  lang/, regress/    output and exit code are compared with the .out file next to the program (--update writes it)
  reject/            must be rejected by `cypra check`; the first line names a part of the message
  std/test_*.cyp     `cypra test`
  examples/          must pass `cypra check`
  rt/                the tests of the runtime in C, each built in several ways (RT below), with the C compiler that cypra uses

With --part 2/3 only every third test runs, beginning with the second one: a slow machine can do the suite in pieces.
With --cores (always for programs with `cores` in their name) loops run on all cores by themselves, also when that does not pay."""
import concurrent.futures as cf, contextlib, ctypes.util, os, shutil, subprocess, sys, tempfile, time
from pathlib import Path

sys.stdout.reconfigure(encoding="utf-8")
ROOT = Path(__file__).resolve().parent.parent
args = sys.argv[1:]
def option(name, default):
    if name in args:
        i = args.index(name); v = args[i + 1]; del args[i:i + 2]; return v
    return default
native = "--native" in args  # compile every program for this CPU, too
if native: args.remove("--native")
cores = "--cores" in args
if cores: args.remove("--cores")
jobs = int(option("-j", max(2, (os.cpu_count() or 4) // 2)))
exe = "cypra.exe" if os.name == "nt" else "cypra"
cypra = str(Path(option("--cypra", os.environ.get("CYPRA", ROOT / "build/bin" / exe))).resolve())
part, parts = map(int, option("--part", "1/1").split("/"))
update = "--update" in args
filters = [a for a in args if not a.startswith("-")]
env = dict(os.environ, CYPRA_STD=str(ROOT / "std"), PYTHONIOENCODING="utf-8", NO_COLOR="1", CYPRA_WINDOW="hidden", CYPRA_AUDIO="off", CYPRA_STRICT="1")

@contextlib.contextmanager
def slot():
    # CYPRA_SLOTS: a folder that all test runs of a machine share. Only so many programs are at work at a time, no matter how many runs there are.
    where = os.environ.get("CYPRA_SLOTS")
    if not where or os.name == "nt": yield; return
    import fcntl
    while True:
        for i in range((os.cpu_count() or 4) + 2):
            with open(f"{where}/{i}", "w") as f:
                try: fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
                except BlockingIOError: continue
                yield
                return
        time.sleep(0.3)

def run_to_end(cmd, cwd, stdin, more):
    # a program that hangs is a child of cypra: after the time limit both have to go
    group = {} if os.name == "nt" else {"start_new_session": True}
    p = subprocess.Popen(cmd, cwd=cwd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, encoding="utf-8", errors="replace", env={**env, **more}, **group)
    # compiling a big program takes a minute of processor time: on a machine that others keep busy the clock runs several times as long
    busy = max(1, os.getloadavg()[0] / (2 * (os.cpu_count() or 4))) if hasattr(os, "getloadavg") else float(os.environ.get("CYPRA_PATIENCE", 1)) # Windows does not tell its load
    try: out, notes = p.communicate(stdin, timeout=240 * busy)
    except subprocess.TimeoutExpired:
        if os.name == "nt": subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
        else: os.killpg(p.pid, 9)
        p.communicate()
        raise
    return subprocess.CompletedProcess(cmd, p.returncode, out, notes)

def call(cmd, cwd, stdin="", more={}):
    try:
        with slot(): r = run_to_end(cmd, cwd, stdin, more)
        # the note about the first run is not part of the output, and must not take a text without a line end with it
        notes = "".join(l for l in r.stderr.splitlines(keepends=True) if "preparing the runtime" not in l)
        out = "\n".join((r.stdout + notes).replace("\r", "").splitlines())
        return r.returncode, out.replace("\\", "/").replace(ROOT.as_posix(), "<cypra>")
    except subprocess.TimeoutExpired:
        return "timeout", ""

def difference(want, got):
    w, g = want.splitlines(), got.splitlines()
    if os.name != "nt": # the .out files are written on Windows; which calls the optimised code still knows differs between systems
        w, g = ([l for l in x if not l.startswith(("called from ", "hint: run it with --debug"))] for x in (w, g))
    for i in range(max(len(w), len(g))):
        a, b = (w[i] if i < len(w) else "<end>"), (g[i] if i < len(g) else "<end>")
        if a != b: return f"line {i + 1}\n      expected: {a[:200]}\n      got:      {b[:200]}" + "".join(f"\n                {l[:200]}" for l in g[1:7] if i == 0) # (why it ended like this)

# name: file in tests/rt, flags, sources of the runtime, arguments. The first lines of the files say more.
SMALL = ["-DMAIN_HEAP=((u64)64<<20)", "-DTHREAD_HEAP=((u64)64<<20)", "-DMARK_STACK_ENTRIES(n)=16384"]
RT = {
    "containers": ("test_containers", [], [], []), "containers_runtime": ("test_containers", ["-DTC_WITH_RUNTIME"], ["gc", "str", "os"], []), "containers_guard": ("test_containers", ["-DTC_GUARD"], [], []),
    "gc": ("test_gc", [], ["gc"], []), "gc_threads": ("test_gc", ["-DCY_MT"], ["gc"], []), "gc_whitebox": ("test_gc", ["-DCY_TEST_WHITEBOX", "-DCY_MT"], [], []),
    "gc_full": ("test_gc", ["-DCY_TEST_FULL", "-DCY_MT"], ["gc", "os", "str", "thread"], []), "gc_small": ("test_gc", SMALL, ["gc"], ["oom"]),
    "os": ("test_os", [], ["os", "gc", "str"], ["quick"]), "os_threads": ("test_os", ["-DCY_MT"], ["thread", "os", "gc", "str"], ["quick"]), "os_stress": ("test_os", ["-DCY_GC_STRESS"], ["os", "gc", "str"], ["quick"]),
    "str_alone": ("test_str", ["-DSTR_STUB"], ["str"], []), "str_plain": ("test_str", ["-DSTR_STUB", "-DCY_NO_SIMD"], ["str"], []), "str": ("test_str", ["-DCY_MT"], ["str", "gc", "os", "thread"], []),
    "str_stress": ("test_str", ["-DCY_MT", "-DCY_GC_STRESS"], ["str", "gc", "os", "thread"], ["fuzz", "300", "1"]),
    "thread": ("test_thread", ["-DCY_MT"], ["thread", "os", "gc", "str"], ["quick"]), "thread_stress": ("test_thread", ["-DCY_MT", "-DCY_GC_STRESS"], ["thread", "os", "gc", "str"], ["quick"]),
    "thread_small": ("test_thread", ["-DCY_MT", "-DMAIN_HEAP=((u64)256<<20)", "-DTHREAD_HEAP=((u64)64<<20)", "-DMARK_STACK_ENTRIES(n)=((n)*1024)"], ["thread", "os", "gc", "str"], ["quick"]),
    "pybridge": ("test_pybridge", [], ["pybridge", "gc", "str", "os"], "core errors calls memory hostile leaks process".split()), "pybridge_threads": ("test_pybridge", ["-DCY_MT"], ["pybridge", "gc", "str", "os", "thread"], "core errors calls memory".split()),
}
def run_rt(name):
    file, flags, sources, words = RT[name]
    with tempfile.TemporaryDirectory(prefix="cypra-rt-", ignore_cleanup_errors=True) as d:      # they make files, and look for tests/rt/test_str.c
        d = Path(d); (d / "tests/rt").mkdir(parents=True); src = ROOT / f"tests/rt/{file}.c"; shutil.copy(src, d / "tests/rt"); prog = d / (f"{name}.exe" if os.name == "nt" else name)
        # a whole Python runs in the tests of the bridge: with the stack that every program gets (driver.rs). The others look at the bottom of a full stack, a small one is right there
        libs = ["-lws2_32", "-lbcrypt", *(["-Wl,--stack,268435456"] if file == "test_pybridge" else [])] if os.name == "nt" else ["-lm", "-lpthread", "-ldl"]
        code, out = call([os.environ.get("CYPRA_CC", "gcc"), "-std=gnu17", "-O2", "-w", *flags, "-I", str(ROOT / "runtime"), str(src), *(str(ROOT / f"runtime/{x}.c") for x in sources), "-o", str(prog), *libs], d)
        if code: return "not built: " + "\n      ".join([l[:300] for l in out.splitlines() if "error" in l or "undefined" in l][:6] or [out[:600]])
        code, out = call([str(prog), *words], d)
        if code: return "\n      ".join([f"exit {code}"] + [l[:300] for l in out.splitlines() if "fail" in l.lower()][:8] + out.splitlines()[-4:])

def run(p):
    kind = p.parent.name
    if kind == "rt": return run_rt(p.name)
    flags, more = ["--native"] if native else [], {}
    if cores or "cores" in p.name: flags.append("--cores"); more = {"CY_SHARE": "1" if cores else "2"}  # rounds in a part, see runtime/cores_rt.h
    if "cores" in p.name: more["CY_GC_STRESS"] = "4096"  # objects of another thread in the wrong heap do not live long then
    if kind == "std":
        code, out = call([cypra, "test", *flags, p.name], p.parent, more=more)
        return None if code == 0 else "\n      ".join([f"exit {code}"] + [l for l in out.splitlines() if not l.startswith("  ok")][:12])
    if kind == "examples":
        code, out = call([cypra, "check", p.name], p.parent)
        return None if code == 0 else out[:600]
    if kind == "reject":
        want = p.read_text(encoding="utf-8").splitlines()[0].removeprefix("# error:").strip()
        code, out = call([cypra, "check", p.name], p.parent)
        return None if code == 1 and want in out else f"expected an error with {want!r}, exit {code}: {out[:300]}"
    code, out = call([cypra, "run", *flags, p.name], p.parent, more=more)
    if p.name.startswith("py_"):
        want = call([sys.executable, "-"], p.parent, p.read_text(encoding="utf-8"))[1]
        return difference(want, out)
    got = f"exit {code}\n{out}\n"
    ref = p.with_suffix(".out")
    if update:
        ref.write_text(got, encoding="utf-8", newline="\n")
        return None
    return difference(ref.read_text(encoding="utf-8"), got) if ref.exists() else "no .out file (use --update)"

files = [p for d in ("tests/lang", "tests/regress", "tests/reject", "examples") for p in sorted((ROOT / d).glob("*.cyp"))]
files += sorted((ROOT / "tests/lang").glob("py_*.py"))  # what is only true in .py files
files += sorted((ROOT / "tests/std").glob("test_*.cyp"))
if os.name != "nt": files = [p for p in files if not p.read_text(encoding="utf-8").startswith("# only on Windows")]
# (tests that begin with "# needs OpenGL" also run on Linux, without a screen, if there is a driver)
if os.name != "nt" and not ctypes.util.find_library("EGL"): files = [p for p in files if not p.read_text(encoding="utf-8").startswith("# needs OpenGL")]
if not cores and not native: files += [ROOT / "tests/rt" / n for n in RT]
files = [p for p in files if (not filters or any(f in p.as_posix() for f in filters)) and not p.name.startswith("_")]
files = files[part - 1::parts]
start, bad = time.time(), 0
with cf.ThreadPoolExecutor(jobs) as pool:
    for p, problem in zip(files, pool.map(run, files)):
        if problem:
            bad += 1
            print(f"FAIL {p.relative_to(ROOT).as_posix()}: {problem}", flush=True)
print(f"{len(files) - bad} of {len(files)} passed in {time.time() - start:.0f} s")
sys.exit(bad > 0)
