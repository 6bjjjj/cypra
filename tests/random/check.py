"""check.py KIND FIRST END [-b CYPRA] [-d STD] [-j N] [--modes a,b] [-k] [--keep FOLDER]     random programs of one kind (or `all`), compared with this Python (3.12 or newer)
check.py shrink FILE [...]                                                                  makes a program smaller that shows a difference
check.py show KIND SEED                                                                     prints a program
KIND: texts containers errors classes functions generators flow order growing calls values (small classes). A difference stops the run (-k: goes on) and is shrunk by itself.
modes: plain, novalues (CYPRA_VALUES=off), nolists (CYPRA_LISTS=off), check (CYPRA_LISTS=check), stress (CY_GC_STRESS=4096), fast (--fast), native. Without --modes: fast for most
programs, and the others in turn. What counts as a fault is in the table CLASSES; what differs on purpose (SPEC, section 16) the generators leave out."""
import ast, concurrent.futures as cf, copy, os, re, subprocess, sys, tempfile, time
from pathlib import Path
HERE = Path(__file__).resolve().parent; ROOT = HERE.parent.parent; sys.path.insert(0, str(HERE)); sys.dont_write_bytecode = True
CLASSES = {"output": "1 prints something else", "crash": "2 dies", "hang": "2 does not end", "internal": "3 internal error of the compiler, or C code that gcc refuses", "refused": "4 a right program is refused"}
MODES = {"plain": ({}, []), "fast": ({}, ["--fast"]), "novalues": ({"CYPRA_VALUES": "off"}, ["--fast"]), "nolists": ({"CYPRA_LISTS": "off"}, ["--fast"]), "check": ({"CYPRA_LISTS": "check"}, ["--fast"]),
         "stress": ({"CY_GC_STRESS": "4096"}, ["--fast"]), "native": ({}, ["--native"])}
TURN = ["fast", "plain", "fast", "novalues", "fast", "nolists", "plain", "check", "fast", "stress"]
KINDS = ["texts", "containers", "errors", "classes", "functions", "generators", "flow", "values", "order", "growing", "calls"]
a = sys.argv[1:]
def option(n, d=None):
    if n in a: i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return v
    return d
def flag(n): return n in a and (a.remove(n) or True)
CYPRA, STD, JOBS = option("-b", os.environ.get("CYPRA", "cypra")), option("-d", str(ROOT / "std")), int(option("-j", 4)); FORCE = option("--modes"); GO_ON = flag("-k"); KEEP = Path(option("--keep", tempfile.gettempdir() + "/cypra_random")); KEEP.mkdir(parents=True, exist_ok=True)

def program(kind, seed):
    if kind == "values": import random_values; return random_values.G(seed).program()
    return __import__(kind).program(seed)
def run(cmd, env, limit):
    try: p = subprocess.run(cmd, capture_output=True, env={**os.environ, "PYTHONIOENCODING": "utf-8", "NO_COLOR": "1", "CYPRA_THREADS": "2", **env}, timeout=limit, stdin=subprocess.DEVNULL)
    except subprocess.TimeoutExpired: return "hang", "", ""
    return p.returncode, p.stdout.decode("utf-8", "replace").replace("\r\n", "\n"), p.stderr.decode("utf-8", "replace").replace("\r\n", "\n")
def python(path, limit=60): return run([sys.executable, "-I", "-c", "import sys; sys.stdout.reconfigure(newline='\\n', encoding='utf-8'); exec(compile(open(sys.argv[1], encoding='utf-8').read(), 'program', 'exec'), {'__name__': '__main__'})", str(path)], {}, limit)
def compare(want, path, mode, only_check=False, limit=1200):
    """None, or (class, what must stay the same while the program shrinks, text for people)"""
    env, opts = MODES[mode]; code, out, err = run([CYPRA, *(["check"] if only_check else ["run", *opts]), str(path)], {"CYPRA_STD": STD, **env}, limit)
    if code == "hang": return "hang", "", f"no end after {limit} s"
    if code == 0 and (out == want or only_check): return None
    said = [l for l in err.splitlines() if "preparing the runtime" not in l]; text = "\n".join(said[:12])
    if "this is a bug in Cypra" in err or "internal error" in err or "panicked" in err or "C compiler" in err and not out:
        l = next((l for l in said if "error:" in l and ".cyp" not in l or "panicked" in l or "internal error" in l), said[0] if said else ""); return "internal", re.sub(r"[0-9]+|'[^']*'|‘[^’]*’", "#", l.split("error:")[-1])[:90], text
    if not out and re.match(r"[^\n]*:\d+:\d+: error:", text): return "refused", re.sub(r"'[^']*'|[0-9]+", "#", text.splitlines()[0].split("error:")[1])[:90], text
    x, y = want.split("\n"), out.split("\n"); k = next((i for i, (u, v) in enumerate(zip(x, y)) if u != v), min(len(x), len(y)))
    label = lambda v: (v[k].split(" ")[0] if k < len(v) else "") if len(v) > k else ""
    if code != 0: return "crash", f"{code} {label(x)} " + re.sub(r"[0-9]+|'[^']*'", "#", (said[-1] if said else ""))[:60], f"exit {code} after line {k}: expected {x[k][:200] if k < len(x) else ''!r}\n{text}"
    return "output", f"{label(x)}|{label(y)}", f"line {k + 1}\n    Python: {x[k][:300] if k < len(x) else '<end>'}\n    Cypra:   {y[k][:300] if k < len(y) else '<end>'}"

# ---------------------------------------------------------------- a smaller program with the same fault
def smaller(text, fault, mode, say=lambda s: None):
    folder = Path(tempfile.mkdtemp(prefix="cypra_shrink")); n = 0; seen = {}; p0 = folder / "p.cyp"; p0.write_text(text, encoding="utf-8", newline="\n")
    quick = fault[0] in ("refused", "internal") and (compare("", p0, mode, True) or ("",))[:2] == fault[:2]          # the compiler says so before it writes any C
    t0 = time.time(); python(p0); limit = max(2, 5 * (time.time() - t0))          # what loses its end when a line goes is not waited for
    def still(t):
        nonlocal n
        if t in seen: return seen[t]
        n += 1; p = folder / f"s{n}.cyp"; p.write_text(t, encoding="utf-8", newline="\n"); code, want, err = python(p, limit); f = compare(want, p, mode, quick, 300 if fault[0] == "hang" else 40) if code == 0 else None
        seen[t] = f is not None and f[:2] == fault[:2]; p.unlink(missing_ok=True); return seen[t]
    def first(trees):
        """The first of these programs that still shows it; several are tried at a time"""
        trees = list(trees)
        with cf.ThreadPoolExecutor(JOBS) as ex:
            for i in range(0, len(trees), JOBS):
                part = trees[i:i + JOBS]
                for t, ok in zip(part, ex.map(lambda t: still(ast.unparse(t) + "\n"), part)):
                    if ok: return t
    def bodies(tree): return [(x, f) for x in ast.walk(tree) for f in ("body", "orelse", "finalbody", "handlers", "cases") if isinstance(getattr(x, f, None), list) and getattr(x, f)]
    def fix(tree):
        for x, f in bodies(tree) if False else [(x, "body") for x in ast.walk(tree) if isinstance(getattr(x, "body", None), list)]:
            if not x.body and not isinstance(x, ast.Module): x.body = [ast.Pass()]
        return tree
    def cuts(tree, size):
        for bi, (x, f) in enumerate(bodies(tree)):
            v = getattr(x, f)
            for i in range(0, len(v), size):
                if len(v[i:i + size]) < size and size > 1 or all(isinstance(s, ast.Pass) for s in v[i:i + size]): continue
                t = copy.deepcopy(tree); y, g = bodies(t)[bi]; del getattr(y, g)[i:i + size]
                if isinstance(y, ast.Try) and not y.handlers and not y.finalbody: continue
                if isinstance(y, ast.Match) and not y.cases: continue
                yield fix(t)
    def lifts(tree):
        """`if c: a` becomes a"""
        for bi, (x, f) in enumerate(bodies(tree)):
            for i, s in enumerate(getattr(x, f)):
                for g in ("body", "orelse", "finalbody"):
                    if isinstance(s, (ast.If, ast.For, ast.While, ast.Try, ast.With)) and getattr(s, g, None):
                        t = copy.deepcopy(tree); y, h = bodies(t)[bi]; getattr(y, h)[i:i + 1] = getattr(getattr(y, h)[i], g); yield t
    def parts(tree):
        """An expression becomes one of its parts, or a plain value; an element of a list goes"""
        nodes = [x for x in ast.walk(tree) if isinstance(x, ast.expr) and not isinstance(getattr(x, "ctx", None), (ast.Store, ast.Del))]
        for k, x in enumerate(nodes):
            for j, kid in enumerate(c for c in ast.iter_child_nodes(x) if isinstance(c, ast.expr)):
                yield lambda k=k, j=j: (k, j)
            for f in ("elts", "values", "args", "keywords", "comparators", "generators"):
                for j in range(len(getattr(x, f, None) or [])): yield lambda k=k, f=f, j=j: (k, f, j)
            if not isinstance(x, (ast.Constant, ast.Name)):
                for c in (0, 1, "", "a"): yield lambda k=k, c=c: (k, None, c)
    def change(tree, how):
        t = copy.deepcopy(tree); nodes = [x for x in ast.walk(t) if isinstance(x, ast.expr) and not isinstance(getattr(x, "ctx", None), (ast.Store, ast.Del))]; x = nodes[how[0]]
        if len(how) == 3 and how[1] is not None:
            v = getattr(x, how[1]); del v[how[2]]
            if isinstance(x, ast.Dict): del x.keys[how[2]]
            if isinstance(x, ast.Compare): del x.ops[how[2]]
            if not v and not isinstance(x, (ast.List, ast.Tuple, ast.Dict, ast.Call)): return None
            return t
        new = ast.Constant(how[2]) if len(how) == 3 else [c for c in ast.iter_child_nodes(x) if isinstance(c, ast.expr)][how[1]]
        for p in ast.walk(t):
            for f, v in ast.iter_fields(p):
                if v is x: setattr(p, f, new); return t
                if isinstance(v, list):
                    for i, y in enumerate(v):
                        if y is x: v[i] = new; return t
    tree = ast.parse(text)
    if not still(ast.unparse(tree) + "\n"): return text, n          # it hangs on the way it is written
    changed = True
    while changed and n < 3000:
        changed = False; size = max([len(getattr(x, f)) for x, f in bodies(tree)] + [1])
        while size:
            while (t := first(cuts(tree, size))): tree, changed = t, True; say(f"{len(ast.unparse(tree).splitlines())} lines after {n} tries")
            size //= 2
        while (t := first(lifts(tree))): tree, changed = t, True
        at = 0; ways = [f() for f in parts(tree)]
        while at < len(ways) and n < 3000:
            some = [(i, t) for i in range(at, min(at + JOBS, len(ways))) if (t := change(tree, ways[i])) is not None]; hit = None
            with cf.ThreadPoolExecutor(JOBS) as ex:
                for (i, t), ok in zip(some, ex.map(lambda x: still(safe(x[1])), some)):
                    if ok and hit is None: hit = (i, t)
            if hit: tree, changed, at = hit[1], True, hit[0]; ways = [f() for f in parts(tree)]
            else: at += JOBS
    return ast.unparse(tree) + "\n", n
def safe(t):
    try: return ast.unparse(t) + "\n"
    except Exception: return "raise"

def report(kind, seed, mode, fault, text):
    p = KEEP / f"{kind}_{seed}.cyp"; p.write_text(text, encoding="utf-8", newline="\n"); print(f"{kind} {seed} ({mode}): {CLASSES[fault[0]]}: {fault[2]}\n  {p}", flush=True)
    small, n = smaller(text, fault, mode); q = KEEP / f"{kind}_{seed}_small.cyp"; q.write_text(small, encoding="utf-8", newline="\n"); code, want, _ = python(q); f = compare(want, q, mode)
    print(f"  smaller, {len(small.splitlines())} lines after {n} tries: {q}\n" + "".join("    | " + l + "\n" for l in small.splitlines()[:60]) + f"  {f[2] if f else 'gone'}", flush=True)
def one(t):
    kind, seed = t; text = program(kind, seed); p = KEEP / f"run_{kind}_{seed}.cyp"; p.write_text(text, encoding="utf-8", newline="\n"); code, want, err = python(p)
    if code != 0: p.unlink(); return t, "python", err.strip().splitlines()[-1] if err.strip() else str(code), text, None
    for mode in FORCE.split(",") if FORCE else [TURN[seed % len(TURN)]]:
        f = compare(want, p, mode)
        if f: p.unlink(); return t, mode, f, text, want
    p.unlink(); return t, None, None, text, want
if __name__ == "__main__":
    if not a: sys.exit(__doc__)
    if os.name == "nt": import ctypes; k = ctypes.windll.kernel32; k.GetCurrentProcess.restype = ctypes.c_void_p; k.SetPriorityClass(ctypes.c_void_p(k.GetCurrentProcess()), 0x40)      # others work on this computer
    sys.stdout.reconfigure(encoding="utf-8")
    if a[0] == "show": print(program(a[1], int(a[2])), end=""); sys.exit()
    if a[0] == "shrink":
        for x in a[1:]:
            mode = FORCE or "fast"; p = Path(x); code, want, err = python(p); f = compare(want, p, mode)
            if code or not f: print(x, "shows nothing:", err[-300:]); continue
            small, n = smaller(p.read_text(encoding="utf-8"), f, mode, lambda s: print("  " + s, flush=True)); q = p.with_name(p.stem + "_small.cyp"); q.write_text(small, encoding="utf-8", newline="\n"); print(f"{q}: {len(small.splitlines())} lines after {n} tries\n{small}")
        sys.exit()
    kinds = KINDS if a[0] == "all" else a[0].split(","); jobs = [(k, s) for s in range(int(a[1]), int(a[2])) for k in kinds]; t0 = time.time(); good = bad = none = 0; kinds_of = {}
    with cf.ThreadPoolExecutor(JOBS) as ex:
        for t, mode, f, text, want in ex.map(one, jobs):
            if mode is None: good += 1; continue
            if mode == "python": none += 1; print(f"{t[0]} {t[1]}: no Python program: {f}", flush=True); continue
            bad += 1; key = (t[0], *(f[:2] if f[0] != "output" else (f[0], ""))); kinds_of.setdefault(key, []).append(t[1])
            if not GO_ON: report(*t, mode, f, text); ex.shutdown(cancel_futures=True); break
            print(f"{t[0]} {t[1]} ({mode}): {CLASSES[f[0]]}: {f[2].splitlines()[0] if f[0] != 'output' else f[2]}", flush=True); (KEEP / f"{t[0]}_{t[1]}.cyp").write_text(text, encoding="utf-8", newline="\n")
    print(f"{good} programs the same, {bad} different, {none} not accepted by Python, {time.time() - t0:.0f} s")
    for k, v in sorted(kinds_of.items(), key=lambda x: -len(x[1])): print(f"  {len(v):4} x {' '.join(k)}   seeds {v[:8]}")
    sys.exit(bad > 0)
