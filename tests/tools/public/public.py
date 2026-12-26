"""public.py [MODULE ...] [--cypra PATH] [--std DIR] [-j N] [--out FILE.json] [--show N] [--known FILE] [--update]     calls every public name of every module of std, and compares with CPython 3.12

What a module offers is read from its source (names.py), what CPython offers from CPython itself, and the types of the parameters from typeshed (types.json.gz). For each function, class, method, property
and operator CPython is asked for calls: values of the right types are tried until it has results, then each optional parameter is given once. calls.py has objects to begin with, and examples for modules
that touch the machine. The same program text then runs with the compiler and with CPython, and the output is compared line by line. So a new function of std is tested as soon as it is there.

agree      the same result, or an exception of the same type; a call that the compiler refuses and CPython answers with a TypeError or AttributeError counts, too
message    the same exception with another text
digits     floats that differ by at most 4 units in the last digit: another library of mathematical functions
differ     another result, or an exception on one side only                          (class 1)
crash      the program ends or hangs                                                 (class 2)
internal   the compiler says that this is its own mistake, or its C code is refused   (class 3)
refused    the compiler refuses a call that CPython answers with a result            (class 4)
big        CPython's result needs whole numbers of more than 64 bits: a known limit

As a stage of the gate: known.json has the calls that differ, crash or are refused today, with their state. The run fails when a call is worse than it says there, or fails and is not there at all; what has
become better is counted. --update writes the list anew, only for the modules of this run."""
import ast, atexit, builtins, concurrent.futures as cf, gzip, importlib, inspect, itertools, json, math, os, queue, re, shutil, subprocess, sys, tempfile, threading, time
HERE = os.path.dirname(os.path.abspath(__file__)); sys.path.insert(0, HERE)
import names as N
from calls import MAKERS, BEFORE, MANUAL, NEVER, CALLS, NOT_HERE
def option(n, d):
    if n in sys.argv: i = sys.argv.index(n); v = sys.argv[i + 1]; del sys.argv[i:i + 2]; return v
    return d
ROOT = os.path.abspath(os.path.join(HERE, "..", "..", ".."))
CYPRA, STD = os.path.abspath(option("--cypra", os.environ.get("CYPRA", "cypra"))), os.path.abspath(option("--std", os.path.join(ROOT, "std")))
JOBS, OUT, SHOW = int(option("-j", "3")), option("--out", "public.json"), int(option("--show", "12"))
KNOWN, UPDATE = option("--known", os.path.join(HERE, "known.json")), "--update" in sys.argv
ENV = dict(os.environ, CYPRA_STD=STD, CYPRA_RUNTIME=os.environ.get("CYPRA_RUNTIME", os.path.join(ROOT, "runtime")), NO_COLOR="1", PYTHONIOENCODING="utf-8", TZ="UTC", CYPRA_WINDOW="hidden", CYPRA_AUDIO="off", COLUMNS="80")
TYPES = json.loads(gzip.open(os.path.join(HERE, "types.json.gz")).read())
# The calls write, rename and delete. On Linux root would be allowed to do that anywhere, so they never run as root: they get the rights of nobody, a folder of their own, and copies of what they
# read (nobody cannot look into /root). Without setpriv the tool does not start.
ROOTED = os.name == "posix" and os.geteuid() == 0
BOX = ["setpriv", "--reuid=65534", "--regid=65534", "--clear-groups"] if ROOTED else []
if ROOTED and not shutil.which("setpriv"): raise SystemExit("public.py does not run calls as root: setpriv is missing, start it as another user")
if ROOTED: tempfile.tempdir = "/var/tmp"                    # TMPDIR may lie where nobody cannot go
CALL_ENV = dict({k: v for k, v in ENV.items() if k != "TMPDIR"}, HOME="/nonexistent") if ROOTED else ENV
def give(d):
    """this folder and all that is in it belong to the user that makes the calls"""
    if ROOTED:
        for x, ds, fs in os.walk(d): [os.chown(q, 65534, 65534, follow_symlinks=False) for q in [x] + [os.path.join(x, f) for f in fs]]
    return d
def tool_folder():
    """the tool where the calls can read it"""
    if not ROOTED: return HERE
    d = tempfile.mkdtemp(prefix="publictool"); atexit.register(shutil.rmtree, d, True); os.chmod(d, 0o755)
    for f in os.listdir(HERE):
        if os.path.isfile(os.path.join(HERE, f)): shutil.copyfile(os.path.join(HERE, f), os.path.join(d, f)); os.chmod(os.path.join(d, f), 0o644)
    return d
LIMIT = 8                                                           # elements of an iterator that are shown
from types_of import modules_of
IMPORTS = sorted([m for m in {*TYPES, *modules_of(STD)} if m != "builtins"], key=len, reverse=True)
def files(d):
    """the folder in which every program begins"""
    os.makedirs(d + "/folder"); os.makedirs(d + "/empty")
    for n, b in (("data.txt", b"one,1\ntwo,2\n\nthree \xc3\xa4\n"), ("data.bin", bytes(range(40))), ("folder/a.txt", b"hello\n"), ("folder/b.TXT", b""), ("conf.ini", b"[s]\na = 1\nb = %(a)s2\n[t]\nc: yes\n")): open(f"{d}/{n}", "wb").write(b)
def imports(text): return sorted({m for m in IMPORTS if re.search(rf"(?<![\w.\"']){re.escape(m)}\.", text)})

# ------------------------------------------------------------------ CPython answers questions
WORKER = r'''
import sys, io, json, importlib, os, shutil, itertools, warnings
warnings.simplefilter("ignore"); out = sys.stdout; sys.path.insert(0, sys.argv[1]); home = os.getcwd()
import public
def fresh():
    os.chdir(home)
    for x in os.listdir("."): (shutil.rmtree if os.path.isdir(x) else os.remove)(x)
    public.files(".")
fresh(); n = 0
for line in sys.stdin:
    q = json.loads(line); space = {}; sys.stdout = sys.stderr = io.StringIO(); a = {}
    try:
        for m in q["imports"]: importlib.import_module(m); space[m.split(".")[0]] = sys.modules[m.split(".")[0]]
        try:
            for s in q["code"][:-1]: exec(s, space)
            r = eval(q["code"][-1], space)
            if r is None: a = {"kind": "none"}
            elif hasattr(r, "__next__") or type(r).__name__ in ("map", "filter", "zip", "reversed", "enumerate"): a = {"kind": "iter", "text": repr([x for _, x in zip(range(8), r)])}
            else:
                t = repr(r); a = {"kind": "opaque" if " at 0x" in t or "object at" in t or t.startswith(("<function", "<built-in", "<bound", "<module", "<_io")) else "value", "text": t[:5000], "type": type(r).__name__}
        except BaseException as e: a = {"kind": "raise", "type": type(e).__name__, "text": str(e)[:300]}
    except BaseException as e: a = {"kind": "raise", "type": type(e).__name__, "text": str(e)[:300]}
    sys.stdout = out; n += 1
    try:
        if q.get("files") or sorted(os.listdir(home)) != ["conf.ini", "data.bin", "data.txt", "empty", "folder"] or os.getcwd() != home: fresh()
    except Exception as e: a["kind"] = "raise"
    print(json.dumps(a), flush=True)
'''
class Python:
    def __init__(self): self.p = None
    def start(self):
        self.d = give(tempfile.mkdtemp(prefix="public")); self.p = subprocess.Popen([*BOX, sys.executable, "-c", WORKER, TOOL], cwd=self.d, env=dict(CALL_ENV, PYTHONHASHSEED="0"), stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True, encoding="utf-8")
        self.q = queue.Queue(); p, q = self.p, self.q; threading.Thread(target=lambda: [q.put(l) for l in p.stdout] and None or q.put(None), daemon=True).start()
    def ask(self, code, touch=False):
        if self.p is None or self.p.poll() is not None: self.start()
        try:
            self.p.stdin.write(json.dumps(dict(code=code, imports=imports("\n".join(code)), files=touch)) + "\n"); self.p.stdin.flush(); a = self.q.get(timeout=4)
        except (queue.Empty, OSError): a = None
        if a is None: self.stop(); return dict(kind="hang", text="")
        return json.loads(a)
    def stop(self):
        if self.p: self.p.kill(); self.p.wait(); shutil.rmtree(self.d, ignore_errors=True); self.p = None

# ------------------------------------------------------------------ finding calls
def call_text(f, ps, chosen):
    """chosen: name of the parameter -> text"""
    out, named = [], False
    for p, kind, _, _ in ps:
        if p not in chosen: named = named or kind in ("only", ""); continue
        v = chosen[p]
        if kind == "*": out += v if not named else []
        elif kind == "key" or named: out.append(f"{p}={v}") if kind != "only" else None
        elif kind != "**": out.append(v)
    return f"{f}({', '.join(out)})"
def combos(lists, most):
    if not lists: yield (); return
    first = tuple(l[0] for l in lists); yield first; n = 1
    for i, l in enumerate(lists):
        for v in l[1:6]: yield (*first[:i], v, *first[i + 1:]); n += 1
    for c in itertools.islice(itertools.product(*[l[:5] for l in lists]), 0, None, 7):
        if n >= most: return
        yield c; n += 1
class Finder:
    def __init__(self, py): self.py = py; self.calls = {}; self.made = {}
    def add(self, name, code, a): self.calls.setdefault(name, {}).setdefault("\n".join(code), a)
    def explore(self, name, f, sigs, setup=(), env=None):
        """tries calls of f with these signatures; keeps some that work and one that raises"""
        good = []; bad = None
        for s in sigs[:6]:
            ps = [p for p in s["params"] if p[1] != "**"]; need = [p for p in ps if p[3] is None and p[1] != "*"]; free = [p for p in ps if p not in need]
            lists = [N.values(t, p, env) for p, k, t, d in need]
            if not all(lists): continue
            base = None; seen = set()
            for c in combos(lists, 45):
                chosen = dict(zip([p[0] for p in need], c)); text = [*setup, call_text(f, ps, chosen)]; a = self.py.ask(text)
                if a["kind"] == "hang": break
                if a["kind"] == "raise":
                    if a["type"] not in ("TypeError", "AttributeError", "NameError", "RecursionError", "SystemExit", "KeyboardInterrupt") and bad is None: bad = (text, a)
                    continue
                key = a["kind"] + a.get("text", "")
                if key in seen: continue
                seen.add(key); base = base or chosen; good.append((text, a))
                if len(seen) >= 3: break
            if base is None: continue
            for p, kind, t, d in free:
                v = N.values(t, p, env); v = [[x, y] for x in v[:4] for y in v[1:2] or [x]][:4] if kind == "*" else ([d] if d and re.fullmatch(r"-?[\w.\"' ]+", d) and "..." not in d else []) + v[:6]
                kept = None
                for x in v:
                    text = [*setup, call_text(f, ps, dict(base, **{p: x}))]; a = self.py.ask(text)
                    if a["kind"] in ("raise", "hang"): continue
                    if kept is None or (a["kind"] + a.get("text", "")) not in seen: kept = (text, a)
                    if (a["kind"] + a.get("text", "")) not in seen: seen.add(a["kind"] + a.get("text", "")); break
                if kept: good.append(kept)
        for text, a in good[:14]: self.add(name, text, a)
        if bad: self.add(name, *bad)
        return [t for t, a in good]
    def makers(self, m, c, sigs, env):
        k = f"{m}.{c}"
        if k not in self.made:
            if k in MAKERS: self.made[k] = MAKERS[k]
            else: self.made[k] = [t[-1] for t in self.explore(f"{k}()", c if m == "builtins" else k, sigs, env=env) if self.py.ask(["o = " + t[-1], "1"])["kind"] == "value"][:2]
        return self.made[k]
BINARY = ["+", "-", "*", "/", "//", "%", "**", "@", "&", "|", "^", "<<", ">>", "==", "!=", "<", "<=", ">", ">=", "in"]
def types_env(m, cls):
    env = {}
    for c, v in cls.items():
        if v: env[c] = v
    return env
def explore_module(m, py):
    t = TYPES.get(m, dict(functions={}, classes={}, values={}, alias={})); ours = N.ours(STD, m) if m != "builtins" else None; mod = importlib.import_module(m); f = Finder(py)
    public = lambda o: {n for n in (getattr(o, "__all__", None) or dir(o)) if n[0] != "_" and not inspect.ismodule(getattr(o, n, None))}
    theirs = public(mod) if m != "builtins" else {n for n in dir(builtins) if n[0] != "_"}
    mine = theirs if ours is None else set(ours["functions"]) | set(ours["classes"]) | ours["values"]
    info = dict(missing=sorted(theirs - mine), extra=sorted(mine - theirs), names={}, uncalled=[])
    say = (lambda n: n) if m == "builtins" else (lambda n: f"{m}.{n}")
    before = [BEFORE[m]] if m in BEFORE else []
    manual = m in MANUAL
    for x in CALLS.get(m, []):
        code = before + x.split(" ;; "); a = py.ask(code, True); words = set(re.findall(r"\w+", x))
        hit = [n for n in mine & theirs if n in words and (m == "builtins" or f"{m}.{n}" in x)] or ["(examples)"]
        f.add(hit[0], code, a)
    classes = {}
    if not manual:
        found = {}
        for c in sorted(t["classes"]):                       # first the objects: they are values for the functions
            if (c in mine or m == "builtins") and hasattr(mod, c) and f"{m}.{c}" not in NEVER:
                x = t["classes"][c]
                found[c] = f.makers(m, c, x["methods"].get("__new__", []) + x["methods"].get("__init__", []), found) if not x["protocol"] else []
        env = types_env(m, found)
        for n in sorted(mine & theirs):
            o = getattr(mod, n)
            if say(n) in NEVER or f"{m}.{n}" in NEVER: continue
            if n in t["functions"]: f.explore(n, say(n), t["functions"][n], before, env)
            elif n in t["classes"]:
                x = t["classes"][n]; f.explore(n, say(n), x["methods"].get("__new__", []) + x["methods"].get("__init__", []), before, env)
                for k in found.get(n, []): f.add(n, [k], py.ask([k]))
            elif not callable(o): f.add(n, [say(n)], py.ask([say(n)]))
            else:                                            # an alias of something, or a function that typeshed does not describe
                try: s = inspect.signature(o); ps = [[p.name, {0: "only", 1: "", 2: "*", 3: "key", 4: "**"}[p.kind], "", None if p.default is p.empty else repr(p.default)] for p in s.parameters.values()]; f.explore(n, say(n), [dict(params=ps)], before, env)
                except (ValueError, TypeError): pass
        # methods, properties and operators of the classes
        for c in sorted(t["classes"]):
            cls = getattr(mod, c, None)
            if not inspect.isclass(cls) or not (c in mine) or not found.get(c) or issubclass(cls, BaseException): continue
            x = t["classes"][c]; have = None if ours is None else ours["classes"].get(c); makers = found[c]
            attrs = {n for n in dir(cls) if n[0] != "_"}; own = attrs if have is None else set(have["methods"]) | set(have["fields"])
            bases = [b for b in (have or {}).get("bases", [])]
            while bases: b = bases.pop().split("[")[0]; y = ours["classes"].get(b); own |= set(y["methods"]) | set(y["fields"]) if y else set(); bases += y["bases"] if y else []
            info["missing"] += [f"{c}.{n}" for n in sorted(attrs - own)] if have is not None and have["methods"] else []
            sigs = {}
            todo, done = [c], set()
            while todo:
                b = todo.pop(0).split("[")[0].split(".")[-1]
                if b in done: continue
                done.add(b); y = t["classes"].get(b) or TYPES["builtins"]["classes"].get(b)
                if y:
                    for k, v in y["methods"].items(): sigs.setdefault(k, v)
                    todo += y["bases"]
            params = {k: v for k, v in env.items()}; params["Self"] = makers
            if m == "builtins" and c in ("list", "tuple", "set", "frozenset", "range"): params.update({"_T": ["3", "1"], "_T_co": ["3", "1"], "_S": ["1"]})
            if m == "builtins" and c == "dict": params.update({"_KT": ['"a"', '"zz"'], "_VT": ["7"], "_T": ["7"]})
            for n in sorted(attrs & own):
                for i, k in enumerate(makers[:3]):
                    setup = [*before, f"o = {k}"]
                    if n in sigs and sigs[n][0]["kind"] != "property" and callable(getattr(cls, n)): f.explore(f"{c}.{n}", f"o.{n}", sigs[n][:3], setup, params)
                    elif callable(getattr(cls, n)): f.explore(f"{c}.{n}", f"o.{n}", [dict(params=[])], setup, params)
                    else: f.add(f"{c}.{n}", [*setup, f"o.{n}"], py.ask([*setup, f"o.{n}"]))
            # operators: with another object of the class, with a number and with a text
            a = makers[0]; b = makers[1] if len(makers) > 1 else makers[0]
            for op in BINARY:
                for y in (b, "3", "2.5" if op != "*" else "2", '"a"'):
                    for l, r in ((a, y), (y, a)):
                        q = py.ask([f"o = {l}", f"o {op} {r}"])
                        if q["kind"] != "raise" or y == b: f.add(f"{c} operators", [f"o = {l}", f"o {op} {r}"], q)
            for x_ in ("-o", "+o", "~o", "not o", "bool(o)", "len(o)", "str(o)", "repr(o)", 'format(o, "")', "int(o)", "float(o)", "abs(o)", "round(o)", "round(o, 1)", "list(o)", "sorted(o)", "o[0]", "o[1:3]", "o[-1]", "o[::2]", "divmod(o, 2)", "o == o", "hash(o) == hash(o)", "iter(o)", "reversed(o)", "tuple(o)", "copy.copy(o) == o", "copy.deepcopy(o) == o", "f'{o}'", "f'{o!r:>30}'"):
                for k in makers[:2]:
                    q = py.ask([f"o = {k}", x_]) if not x_.startswith("copy") else dict(kind="raise", type="NameError", text="")
                    if q["kind"] != "raise": f.add(f"{c} operators", [f"o = {k}", x_], q)
    called = {n.split(".")[0].split(" ")[0].split("(")[0] for n in f.calls}
    info["uncalled"] = sorted(n for n in mine & theirs if n not in called and not (inspect.isclass(getattr(mod, n, None)) and issubclass(getattr(mod, n), BaseException)))
    return m, info, f.calls

def explore_ours(m):
    """a module that CPython does not have: every name once with the first value of each type, and once with each optional parameter"""
    o = N.ours(STD, m); o["functions"] = {k: v for k, v in o["functions"].items() if k in o["here"] and not k.startswith(("cy", "bg"))}; o["classes"] = {k: v for k, v in o["classes"].items() if k in o["here"]}; calls = {}; info = dict(missing=[], extra=[], names={}, uncalled=[]); env = {}
    def fit(p, t):
        t = o["types"].get(t.rstrip("?"), t)
        return env.get(t.rstrip("?").split(".")[-1]) or (N.OURS[p] if not t and p in N.OURS else N.values(t, p, env))
    def shapes(f, name, setup, params):
        ps = [p for p in params if p[1] != "**"]; need = [p for p in ps if p[3] is None and p[1] != "*"]; lists = [fit(p, t) for p, _, t, _ in need]
        if not all(lists): return
        base = {p[0]: l[0] for p, l in zip(need, lists)}; add = lambda c: calls.setdefault(name, {}).setdefault("\n".join([*setup, call_text(f, ps, c)]), dict(kind="ours"))
        add(base)
        for p, l in zip(need, lists):
            for v in l[1:3]: add(dict(base, **{p[0]: v}))
        for p, kind, t, d in ps:
            if p in base: continue
            v = [x for x in fit(p, t) if x != "None"][:2]
            for x in v: add(dict(base, **{p: [x] if kind == "*" else x}))
    for c, x in o["classes"].items():
        if f"{m}.{c}" in MAKERS: env[c] = MAKERS[f"{m}.{c}"]
        elif x["kind"] in ("class", "struct") and "__init__" in x["methods"]:
            need = [p for p in x["methods"]["__init__"]["params"] if p[3] is None and p[1] not in ("*", "**")]; v = [fit(p, t) for p, _, t, _ in need]
            if all(v): env[c] = [f"{m}.{c}({', '.join(l[0] for l in v)})"]
    for k, v in MAKERS.items(): env.setdefault(k.split(".")[-1], v)
    env = {k: v for k, v in env.items() if v}
    for n, f in o["functions"].items(): shapes(f"{m}.{n}", n, [], f["params"])
    for c, x in o["classes"].items():
        if not env.get(c): continue
        calls.setdefault(c, {})[env[c][0]] = dict(kind="ours")
        for n, f in x["methods"].items():
            if n[0] == "_" and not (n.startswith("__") and n[2:-2] in OPERATORS): continue
            for k in env[c][:3]:
                if n[0] == "_":
                    op, two = OPERATORS[n[2:-2]]
                    for r in ([env[c][-1], "2", "2.0"] if two else [""]): calls.setdefault(f"{c} operators", {})[f"o = {k}\n" + op.format("o", r)] = dict(kind="ours")
                elif f["kind"] == "property": calls.setdefault(f"{c}.{n}", {})[f"o = {k}\no.{n}"] = dict(kind="ours")
                else: shapes(f"o.{n}", f"{c}.{n}", [f"o = {k}"], f["params"])
    info["uncalled"] = sorted((set(o["functions"]) | set(o["classes"])) - {n.split(".")[0].split(" ")[0] for n in calls})
    return m, info, calls
OPERATORS = {k: (v, "{1}" in v) for k, v in dict(add="{0} + {1}", sub="{0} - {1}", mul="{0} * {1}", truediv="{0} / {1}", floordiv="{0} // {1}", mod="{0} % {1}", matmul="{0} @ {1}", radd="{1} + {0}", rmul="{1} * {0}", rsub="{1} - {0}", eq="{0} == {1}", lt="{0} < {1}", len="len({0})", bool="bool({0})", neg="-{0}", abs="abs({0})", str="str({0})", repr="repr({0})", iter="[x for x in {0}]", getitem="{0}[0]", contains="1 in {0}", hash="hash({0})").items()}

# ------------------------------------------------------------------ the same text for both
def function(i, code, a):
    s = [f"def c{i}():", "    try:"]; body = code[:-1]; e = code[-1]; k = a["kind"]
    if k == "none": body = [*body, e, f'print("\\n{i} = None")']
    elif k == "iter": body = [*body, "r = []", f"for i, v in enumerate({e}):", f"    if i == {LIMIT}: break", "    r.append(repr(v))", f'print("\\n{i} =", r)']
    elif k == "ours": body = [*body, e, f'print("\\n{i} = done")']
    elif k == "opaque": body = [*body, f"r = {e}", f'print("\\n{i} = (" + type(r).__name__ + ")")']
    elif k == "raise": body = [*body, f"r = {e}", f'print("\\n{i} = (a result)")']
    else: body = [*body, f"r = {e}", f'print("\\n{i} =", repr(r))']
    if len(code) > 1 and code[-2].startswith("o = ") and k != "raise" and " at 0x" not in a.get("after", ""): pass
    return s + ["        " + x for x in body] + [f'    except Exception as e: print("\\n{i} !", type(e).__name__ + ":", e)', f'    except SystemExit as e: print("\\n{i} ! SystemExit:", e)' if "exit" in e else ""]
def program(items):
    out, where = [], {}; mods = imports("\n".join(c for _, code, _ in items for c in code)); out += [f"import {m}" for m in mods]
    for i, code, a in items:
        for l in function(i, code, a):
            if l: out.append(l); where[len(out)] = i
    out += ["def main():"] + [f"    c{i}()" for i, _, _ in items] + ["main()"]
    return "\n".join(out) + "\n", where
def run(cmd, d, limit, env=ENV):
    p = subprocess.Popen(cmd, cwd=d, env=env, stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.PIPE, start_new_session=os.name != "nt")
    try: o, e = p.communicate(timeout=limit); c = p.returncode
    except subprocess.TimeoutExpired:
        if os.name != "nt": os.killpg(p.pid, 9)
        else: subprocess.run(["taskkill", "/T", "/F", "/PID", str(p.pid)], capture_output=True)
        o, e = p.communicate(); c = "time"
    return c, o.decode("utf-8", "replace").replace("\r", ""), e.decode("utf-8", "replace").replace("\r", "")
def lines(o):
    out, last = {}, None
    for l in o.split("\n"):
        x = re.match(r"(\d+) (=|!) ?(.*)$", l)
        if x: last = int(x[1]); out[last] = (x[2], x[3])
        elif last is not None and l: out[last] = (out[last][0], out[last][1] + "\n" + l)
    return out
def batch(items):
    """runs these calls with both; gives number -> (state, what we say, what CPython says)"""
    res, items = {}, list(items); d = tempfile.mkdtemp(prefix="publicrun"); src = d + "/publiccalls.cyp"
    def write(): t, w = program(items); open(src, "w", encoding="utf-8", newline="\n").write(t); return w
    def drop(i, *why): res[i] = why; items[:] = [x for x in items if x[0] != i]
    while items:
        w = write(); c, o, e = run([CYPRA, "check", src], d, 200)
        if c == 0: break
        # each error with the notes that follow it; the last place in our program is the call
        t = (o + e).strip(); marks = [x.start() for x in re.finditer(r"^\S.*?: error: ", t, re.M)] or [0]; hit = False
        for j, z in enumerate(marks):
            part = t[z:marks[j + 1] if j + 1 < len(marks) else None]; at = [int(x[1]) for x in re.finditer(r"publiccalls\.cyp:(\d+):\d+: ", part)]; i = next((w[l] for l in reversed(at) if l in w), None)
            if i is None or i in res: hit = hit or i is not None; continue
            hit = True; drop(i, "internal" if "bug in" in part or "internal error" in part or "panicked" in part else "refused", re.sub(r"^.*?: error: ", "", part.split("\n")[0])[:300], "")
        if not hit:
            if len(items) == 1: drop(items[0][0], "internal" if "bug" in t or "panicked" in t else "refused", t[:300], ""); continue
            shutil.rmtree(d, ignore_errors=True); h = len(items) // 2; res.update(batch(items[:h])); res.update(batch(items[h:])); return res
    def ran(cmd):
        e = tempfile.mkdtemp(prefix="publicdir"); files(e); give(e)
        if ROOTED: os.chmod(d, 0o755)               # the program lies here
        try: return run([*BOX, *cmd], e, 60, CALL_ENV)
        finally: shutil.rmtree(e, ignore_errors=True)
    while items:
        write(); c, o, e = run([CYPRA, "build", src, "-o", d + "/p.exe"], d, 400)
        if c != 0:
            if len(items) == 1: drop(items[0][0], "internal", (o + e).strip()[:300], ""); continue
            shutil.rmtree(d, ignore_errors=True); h = len(items) // 2; res.update(batch(items[:h])); res.update(batch(items[h:])); return res
        c, o, e = ran([d + "/p.exe"]); got = lines(o); gone = [x[0] for x in items if x[0] not in got]
        if c == 0 and not gone: break
        order = [x[0] for x in items]; done = [i for i in order if i in got]; k = gone[0] if gone else done[-1]
        drop(k, "crash", f"ended with {c}: {e.strip()[-250:]}", "")
    if items and items[0][2]["kind"] == "ours":
        for i, code, q in items: res[i] = ("agree" if got[i][0] == "=" else "differ" if got[i][1].startswith(("IndexError", "KeyError", "AssertionError", "RecursionError")) else "message", " ".join(got[i])[:300], "")
    elif items:
        write(); a, b = [lines(ran([sys.executable, "-X", "utf8", src])[1]) for _ in range(2)]
        for i, code, q in items: res[i] = judge(got.get(i), a.get(i), b.get(i), q)
    shutil.rmtree(d, ignore_errors=True)
    return res
def same_value(x, y):
    if x == y: return True
    try: p, q = ast.literal_eval(x), ast.literal_eval(y)
    except (ValueError, SyntaxError, MemoryError, RecursionError): return False
    return type(p) is type(q) and p == q and isinstance(p, (set, frozenset, dict))
def same_digits(x, y):
    """the same text except for the last digits of floats"""
    f = r"-?\d+\.\d+(?:e[+-]?\d+)?|-?\d+e[+-]?\d+"; p, q = re.findall(f, x), re.findall(f, y)
    return bool(p) and len(p) == len(q) and re.split(f, x) == re.split(f, y) and all(abs(float(a) - float(b)) <= 4 * math.ulp(max(abs(float(a)), abs(float(b)))) for a, b in zip(p, q))
def judge(got, a, b, q):
    if a is None: return "agree", "", "CPython gave nothing"
    hide = lambda t: re.sub(r"0x[0-9a-fA-F]+", "0x", t)
    show = lambda t: "" if t is None else (t[0] + " " + t[1])[:400]
    if a != b or got is None: return ("agree" if got and got[0] == a[0] else "differ"), show(got), show(a) + "   (changes from run to run)"
    if got[0] != a[0]:
        if a[0] == "=" and "OverflowError" in got[1] and re.search(r"\d{19,}", a[1]): return "big", show(got), show(a)
        return "differ", show(got), show(a)
    if a[0] == "=": return ("agree" if same_value(hide(got[1]), hide(a[1])) else "digits" if same_digits(got[1], a[1]) else "big" if re.search(r"\d{20,}", a[1]) else "differ"), show(got), show(a)
    t = lambda s: s.split(":")[0]
    return ("differ" if t(got[1]) != t(a[1]) else "agree" if got[1] == a[1] else "message"), show(got), show(a)
def main():
    global TOOL
    TOOL = tool_folder()
    d = give(tempfile.mkdtemp(prefix="publicdir")); c, o, e = run([*BOX, sys.executable, "-c", "import os; print(os.name == 'nt' or os.geteuid() != 0, os.listdir('.'))"], d, 30, CALL_ENV); shutil.rmtree(d, ignore_errors=True)
    if o.strip() != "True []": raise SystemExit(f"public.py cannot make calls without the rights of root here: {o} {e}")
    has = lambda m: importlib.util.find_spec(m) is not None
    from types_of import modules_of
    mods = [a for a in sys.argv[1:] if a[0] != "-"] or [m for m in TYPES if m == "builtins" or N.file_of(STD, m)] + [m for m in modules_of(STD) if m not in TYPES and m not in NOT_HERE and not m.startswith("numpy")]
    t0 = time.time(); found = {}
    def look(m):
        if m not in TYPES: return explore_ours(m)
        py = Python()
        try: return explore_module(m, py)
        finally: py.stop()
    with cf.ThreadPoolExecutor(JOBS) as ex:
        for m, info, calls in ex.map(look, mods): found[m] = (info, calls)
    items, home, n = {}, {}, 0
    for m, (info, calls) in found.items():
        items[m] = []
        for name, c in calls.items():
            for code, a in c.items():
                if a["kind"] != "hang": n += 1; items[m].append((n, code.split("\n"), a)); home[n] = (m, name, code)
    print(f"{n} calls of {sum(len(c) for _, c in found.values())} names found in {time.time() - t0:.0f} s", flush=True)
    jobs = [v[i:i + 40] for v in items.values() for i in range(0, len(v), 40)]; res = {}
    with cf.ThreadPoolExecutor(JOBS) as ex:
        for k, r in enumerate(ex.map(batch, jobs)): res.update(r)
    kind = {i: a["kind"] for v in items.values() for i, _, a in v}; why = {i: a for v in items.values() for i, _, a in v}
    for i, (s, x, y) in list(res.items()):                   # refused, and CPython does not accept it either
        if s == "refused": q = why[i]; res[i] = ("agree" if q["kind"] == "raise" and q["type"] in ("TypeError", "AttributeError", "ValueError") else "big" if re.search(r"\d{20,}", q.get("text", "")) else "refused", x, (q["kind"] + " " + q.get("type", "") + " " + q.get("text", ""))[:400])
    json.dump(dict(calls=[dict(module=home[i][0], name=home[i][1], code=home[i][2], state=s, ours=x, python=y) for i, (s, x, y) in sorted(res.items())], modules={m: info for m, (info, _) in found.items()}), open(OUT, "w", encoding="utf-8"), ensure_ascii=False, indent=0)
    STATES = ["agree", "message", "digits", "differ", "crash", "internal", "refused", "big"]; total = dict.fromkeys(STATES, 0); T = [0] * 6
    print("| module | names | called | compile | agree | missing | calls | " + " | ".join(STATES) + " |\n|" + "---|" * (7 + len(STATES)))
    for m in mods:
        info, calls = found[m]; by = {}
        for i, (s, _, _) in res.items():
            if home[i][0] == m: by.setdefault(home[i][1], []).append(s)
        cnt = {s: sum(v.count(s) for v in by.values()) for s in STATES}; [total.__setitem__(s, total[s] + cnt[s]) for s in STATES]
        row = [len(by) + len(info["uncalled"]), len(by), sum(any(s not in ("refused", "internal") for s in v) for v in by.values()), sum(all(s in ("agree", "message", "digits", "big") for s in v) for v in by.values()), len(info["missing"]), sum(cnt.values())]; T = [x + y for x, y in zip(T, row)]
        print(f"| {m} | " + " | ".join(map(str, row)) + " | " + " | ".join(str(cnt[s] or "") for s in STATES) + " |")
    print("| **all** | " + " | ".join(map(str, T)) + " | " + " | ".join(str(total[s]) for s in STATES) + " |")
    for s in ("crash", "internal", "differ", "refused"):
        v = [(home[i], x, y) for i, (z, x, y) in sorted(res.items()) if z == s]
        if v: print(f"\n{s}: {len(v)}")
        for (m, name, code), x, y in v[:SHOW]: print(f"  {m}: {code!r}\n      ours:    {x[:200]!r}\n      CPython: {y[:200]!r}")
    print(f"{time.time() - t0:.0f} s")
    RANK = {"agree": 0, "message": 0, "digits": 0, "big": 0, "refused": 1, "differ": 2, "crash": 3, "internal": 3}
    now = {f"{home[i][0]}: {home[i][2]}": s for i, (s, _, _) in res.items()}; old = json.load(open(KNOWN, encoding="utf-8")) if os.path.exists(KNOWN) else {}
    if UPDATE:
        keep = {k: v for k, v in old.items() if k.split(": ")[0] not in mods}; keep.update({k: v for k, v in now.items() if RANK[v]})
        json.dump(dict(sorted(keep.items())), open(KNOWN, "w", encoding="utf-8", newline="\n"), indent=0, ensure_ascii=False); print(f"known.json: {len(keep)} calls"); return False
    worse = [(k, v, old.get(k, "agree")) for k, v in now.items() if RANK[v] > RANK.get(old.get(k), 0)]; better = sum(RANK[now[k]] < RANK[v] for k, v in old.items() if k in now)
    print(f"against known.json: {len(worse)} worse, {better} better")
    for k, v, o in worse[:40]: print(f"  WORSE {k!r}: {o} -> {v}")
    return bool(worse)
if __name__ == "__main__": sys.exit(main())
