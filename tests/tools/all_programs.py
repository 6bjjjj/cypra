#!/usr/bin/env python3
"""The compiler never fails by itself: every program that we have, whole and broken, is compiled in many ways. Wanted: no "this is a bug in Cypra", no internal error, no C code that gcc
refuses, no hang. A message about the program is always right here, also for whole programs: whether it should have been accepted is another question (it is listed, not counted).

    python tests/tools/all_programs.py whole  [options] FOLDER...     C code of every program with every combination of switches; gcc reads each of them (-fsyntax-only)
    python tests/tools/all_programs.py build  [options] FOLDER...     real programs: --debug, --fast, --native, --cores, CYPRA_UNITS=2, wide on and off, one after the other for each file
    python tests/tools/all_programs.py broken [options] FOLDER...     each file cut off at -n random places, and with -n random words changed: only the compiler itself

-n N (20)   -s SEED (1)   -j JOBS (8)   -b CYPRA   -k FOLDER: keeps each failing program there   -o FILE: the list of all failures   -t SECONDS a program may take to compile (120)"""
import collections, concurrent.futures as cf, hashlib, itertools, os, pathlib, random, re, shutil, subprocess, sys, tempfile, time

ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return type(d)(v)
N, SEED, JOBS, LIMIT = take("-n", 20), take("-s", 1), take("-j", 8), take("-t", 120); CYPRA = os.path.abspath(take("-b", os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))); KEEP = take("-k", ""); OUT = take("-o", "")
if len(A) < 2: sys.exit(__doc__)
MODE, FOLDERS = A[0], A[1:]; GCC = os.environ.get("CYPRA_CC", "gcc"); LOW = {"creationflags": subprocess.BELOW_NORMAL_PRIORITY_CLASS} if os.name == "nt" else {}
BAD = re.compile(r"internal error|this is a bug in Cypra|panicked at|stack overflow|rejected the generated code|compiler failed on the Cypra runtime|attempt to|index out of bounds", re.I)
SKIP = ("target", "__pycache__", "node_modules", ".git"); T = pathlib.Path(tempfile.mkdtemp(prefix="cypra_all_")); ENV = dict(os.environ, CYPRA_STD=str(ROOT / "std"), NO_COLOR="1", CYPRA_CACHE=str(T / "cache"))

ENDS = collections.Counter()      # how the compiler ended: a search that finds nothing has to show that it looked
HEADERS = collections.defaultdict(list)
def programs():
    seen, out = set(), []
    for top in FOLDERS:
        top = pathlib.Path(top)
        for d, ds, fs in os.walk(top) if top.is_dir() else [(str(top.parent), [], [top.name])]:
            ds[:] = sorted(x for x in ds if x not in SKIP and not x.startswith("cache"))
            for f in fs:
                if f.endswith(".h"): HEADERS[f].append(pathlib.Path(d).resolve())
            for f in sorted(fs):
                p = (pathlib.Path(d) / f).resolve()
                if p.suffix not in (".cyp", ".py") or p.stat().st_size > 400_000: continue
                b = p.read_bytes(); h = hashlib.md5(b.replace(b"\r\n", b"\n") + (b"" if p.parent.name in ("std",) else b"")).hexdigest()
                if h not in seen: seen.add(h); out.append(p)      # the same file in many trees counts once
    return out

def run(cmd, cwd, env=None, limit=LIMIT):
    """exit code (None: too long), output"""
    p = subprocess.Popen([str(c) for c in cmd], cwd=cwd, env=dict(ENV, **(env or {})), stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, **LOW, **({} if os.name == "nt" else {"start_new_session": True}))
    try: o, e = p.communicate(timeout=limit)
    except subprocess.TimeoutExpired:
        if os.name == "nt": subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
        else: os.killpg(p.pid, 9)
        p.communicate(); return None, "", f"not finished after {limit} s"
    ENDS[f"exit {p.returncode}"] += 1
    return p.returncode, o.decode("utf-8", "replace"), e.decode("utf-8", "replace")

def verdict(code, err):
    """None: fine; else what is wrong. A panic ends with 101, a crash with a negative number or 0xC0000..."""
    if code is None: return "HANG " + err
    err = re.sub(r"(?m)^ *\d+ \|.*\n?", "", err)      # lines of the program, which may say anything
    if BAD.search(err): return "INTERNAL " + BAD.search(err)[0] + ": " + next((l for l in err.splitlines() if BAD.search(l)), "")[:260]
    if code not in (0, 1): return f"DIED with exit code {code & 0xFFFFFFFF:#x} {err[-200:]!r}"
    if code == 1 and not err.strip(): return "SILENT: exit code 1 without a message"

SWITCH = [[], ["--debug"], ["--native"], ["--fast"], ["--cores"]]
def whole(p):
    bad, refused = [], None; d = T / f"w{hashlib.md5(str(p).encode()).hexdigest()[:12]}"; d.mkdir(exist_ok=True); done = set()
    try:
        for cmd, sw, ver in itertools.product(("build", "test"), SWITCH, ("off", "", "2")):
            if cmd == "test" and (sw or ver): continue
            env = {"CYPRA_VERSIONS": ver} if ver else {}
            code, out, err = run([CYPRA, cmd, *sw, "--emit-c", p.name], p.parent, env); v = verdict(code, err); name = " ".join([cmd, *sw, *(f"{k}={x}" for k, x in env.items())])
            if v: bad.append((name, v)); continue
            if code: refused = refused or next((l for l in err.splitlines() if l.strip()), "")[:200]; continue
            h = hashlib.md5(out.encode()).hexdigest()
            if h in done: continue
            done.add(h); c = d / f"{len(done)}.c"; c.write_text(out, encoding="utf-8", newline="\n")
            opts = ["-O0" if "--debug" in sw else "-O1", *(["-march=native"] if "--native" in sw else [])]
            dirs = [p.parent]
            for _ in range(6):      # a header lies next to the module that names it, which may be in another folder
                code, _, err = run([GCC, "-std=gnu17", "-w", *opts, "-fsyntax-only", "-I", ROOT / "runtime", "-I", LIB, *(x for i in dirs for x in ("-I", i)), c], d)
                m = re.search(r"fatal error: (\S+): No such file", err); more = [x for x in HEADERS.get(m[1].split("/")[-1], []) if x not in dirs] if m else []
                if not more: break
                dirs += more[:1]
            if code: bad.append((name, "C CODE " + next((l for l in err.splitlines() if "error" in l), err[:200] if code is not None else "gcc did not finish")[-260:]))
    finally: shutil.rmtree(d, ignore_errors=True)
    return p, bad, refused

WAYS = [("plain", [], {}), ("many files", [], {"CYPRA_UNITS": "2"}), ("no versions", [], {"CYPRA_VERSIONS": "off", "CYPRA_UNITS": "0"}), ("debug", ["--debug"], {}), ("fast", ["--fast"], {}), ("native", ["--native"], {"CYPRA_UNITS": "2"}), ("cores", ["--cores"], {})]
def build(p):
    bad, refused = [], None; d = T / f"b{hashlib.md5(str(p).encode()).hexdigest()[:12]}"; d.mkdir(exist_ok=True)
    try:
        for name, sw, env in WAYS:
            code, _, err = run([CYPRA, "build", *sw, p.name, "-o", d / "x.exe"], p.parent, env); v = verdict(code, err)
            if v: bad.append((name, v))
            elif code:
                refused = next((l for l in err.splitlines() if l.strip()), "")[:200]
                if name == "plain": break       # the program itself: the other ways say the same
                bad.append((name, "ONLY HERE refused: " + refused))
    finally: shutil.rmtree(d, ignore_errors=True)
    return p, bad, refused

WORDS = "def class return if else elif for while in not and or None True self ( ) [ ] { } : , . = == + - * / // % ** -> @ lambda try except finally raise with as import from yield async await match case struct enum trait 0 1 -1 9223372036854775807 9223372036854775808 1e400 0x '' \"\"\" ''' f' b' \\ \n \t ; ? ! ~ ^ & | << >> ... int str float bool list dict set tuple u8 f32 i64 list[ dict[ Optional[ print len range super() __init__ __eq__ T é \0 \ufeff ٣ 𝔘".split(" ")
def broken(p):
    text = p.read_text(encoding="utf-8", errors="replace"); r = random.Random(f"{SEED} {p.name} {len(text)}"); bad = []; d = T / f"k{hashlib.md5(str(p).encode()).hexdigest()[:12]}"; shutil.copytree(p.parent, d, ignore=lambda a, fs: [f for f in fs if not f.endswith((".cyp", ".h")) or os.path.getsize(os.path.join(a, f)) > 400_000]) if len(os.listdir(p.parent)) < 60 else d.mkdir()
    try:
        ws = [m.span() for m in re.finditer(r"\w+|[^\w\s]", text)]
        for k in range(2 * N):
            if not ws: break
            if k < N: t = text[:r.randrange(1, len(text) + 1)]; what = f"cut {k}"
            else:
                t = text; n = r.choice([1, 1, 1, 2, 4])
                for a, b in sorted(r.sample(ws, min(n, len(ws))), reverse=True):
                    new = r.choice([r.choice(WORDS), r.choice(WORDS), text[slice(*r.choice(ws))], "", text[a:b] * 2, text[a:b] + " " + r.choice(WORDS)]); t = t[:a] + new + t[b:]
                what = f"word {k - N}"
            f = d / "broken_program.cyp"; f.write_text(t, encoding="utf-8", errors="surrogatepass", newline="\n"); how = r.choice([["check"], ["build", "--emit-c"], ["build", "--emit-c"], ["check", "--explain"]])
            code, _, err = run([CYPRA, *how, f.name], d, limit=min(LIMIT, 60))
            if code is None: code, _, err = run([CYPRA, *how, f.name], d, limit=min(LIMIT, 60))      # a machine that stood still for a minute is no fault of the compiler
            v = verdict(code, err)
            if v:
                bad.append((f"{what} {' '.join(how)}", v))
                if KEEP: os.makedirs(KEEP, exist_ok=True); (pathlib.Path(KEEP) / f"{p.stem}_{SEED}_{what.replace(' ', '')}.cyp").write_text(f"# {' '.join(how)}: {v[:200]}\n".replace("\0", "") + t, encoding="utf-8", errors="surrogatepass", newline="\n")
    finally: shutil.rmtree(d, ignore_errors=True)
    return p, bad, None

if "unknown option" in run([CYPRA, "build", "--cores", "no_such_file.cyp"], T)[2]: SWITCH.remove(["--cores"]); WAYS = [w for w in WAYS if w[1] != ["--cores"]]      # a compiler of before that option
LIB = T / "lib"; LIB.mkdir(); shutil.copytree(ROOT / "std", LIB / "std", ignore=lambda a, fs: [f for f in fs if f.endswith((".cyp", ".pyc"))])
start = time.time(); todo = programs(); failed = 0; refusals = []; lines = []; print(f"{len(todo)} different programs", flush=True)
with cf.ThreadPoolExecutor(JOBS) as ex:
    for p, bad, refused in ex.map({"whole": whole, "build": build, "broken": broken}[MODE], todo):
        if refused: refusals.append(f"refused {p}: {refused}")
        for how, v in bad: failed += 1; lines.append(f"{p} [{how}]: {v}"); print("FAIL", lines[-1][:420], flush=True)
if OUT: pathlib.Path(OUT).write_text("\n".join(lines + refusals) + "\n", encoding="utf-8")
shutil.rmtree(T, ignore_errors=True); print(f"{len(todo)} programs, {failed} failures, {len(refusals)} refused with a message, {time.time() - start:.0f} s; runs: {dict(ENDS)}"); sys.exit(failed > 0)
