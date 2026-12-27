"""random_aliases.py CYPRA FIRST COUNT [-j N] [--keep FOLDER]: may a task read this global variable?

Each program makes a few global variables out of one another in random ways: copies, aliases, parts, constructors, methods, closures, generators, loops. Then a task reads one of them
while the program changes another one. CPython runs the same program without the task and says which objects the change touches, and whether the task would see one of them.
A program with such a data race has to be refused. One without may be refused as well, because the compiler does not know everything; how often it is accepted is shown at the end."""
import concurrent.futures as cf, os, random, subprocess, sys, tempfile
from pathlib import Path

HEAD = '''import copy
class Box:
    def __init__(self, xs: list[list[int]]): self.xs = xs
    def get(self) -> list[list[int]]: return self.xs
    def put(self, r: list[int]): self.xs.append(r)
class Sub(Box):
    def get(self) -> list[list[int]]: return [self.xs[0]]
class Copy(Box):
    def __init__(self, xs: list[list[int]]): self.xs = [r[:] for r in xs]
def make(n: int) -> list[list[int]]: return [[i, i + 1] for i in range(n)]
def keep(a: list[list[int]]) -> list[list[int]]: return a
def pick(a: list[list[int]], k: int = 0) -> list[int]: return a[k]
def both(a: list[list[int]], b: list[list[int]]) -> list[list[int]]: return [a[0], b[-1]]
def fresh(a: list[list[int]]) -> list[list[int]]: return [[len(a)], [len(a[0])]]
def rows_of(a: list[list[int]]):
    for r in a: yield r
def lengths(a: list[list[int]]):
    for r in a: yield [len(r)]
def outer(a: list[list[int]]):
    def inner() -> list[list[int]]: return a
    return inner
def store(a: list[list[int]], r: list[int]): a.append(r)
def first_of(m: dict[str, list[int]]) -> list[int]:
    for v in m.values(): return v
    return [0]
def size(a: list[list[int]]) -> int: return sum(len(r) for r in a)
'''

def pick_of(r, have, kind):
    v = [n for n, k in have if k == kind]
    return r.choice(v) if v else None

def value(r, have):
    """(kind, text) of a new variable; A, M, B, R stand for older ones of each kind"""
    ways = [("rows", "[[1], [2, 3]]"), ("rows", "[[k, k] for k in range(3)]"), ("rows", "make(3)"), ("map", '{"a": [1], "b": [2]}'), ("box", "Box([[1], [2]])"), ("row", "[1, 2, 3]"), ("box", "Sub(make(2))")]
    old = [("rows", "A"), ("rows", "A[:]"), ("rows", "[r for r in A]"), ("rows", "list(A)"), ("rows", "[A[0]]"), ("rows", "A + [[9]]"), ("rows", "keep(A)"), ("rows", "sorted(A, key=lambda r: r[0])"),
        ("rows", "list(M.values())"), ("rows", "B.xs"), ("rows", "B.get()"), ("rows", "list(rows_of(A))"), ("rows", "outer(A)()"), ("rows", "[pick(A), [5]]"), ("rows", "list(map(lambda r: r, A))"),
        ("rows", "[r for _, r in enumerate(A)]"), ("rows", "[x for x, y in zip(A, A)]"), ("rows", "[*A]"), ("rows", "[R]"), ("rows", "[R, [4]]"), ("rows", "both(A, A)"), ("rows", "[max(A, key=len)]"), ("rows", "(A if len(A) > 1 else [[0]])"),
        ("rows", "[r[:] for r in A]"), ("rows", "[list(r) for r in A]"), ("rows", "copy.deepcopy(A)"), ("rows", "[[x for x in r] for r in A]"), ("rows", "[sorted(r) for r in A]"), ("rows", "[r + [1] for r in A]"), ("rows", "fresh(A)"),
        ("rows", "list(lengths(A))"), ("rows", "[[len(r)] for r in A]"),
        ("map", '{"a": A[0]}'), ("map", "{str(i): r for i, r in enumerate(A)}"), ("map", "dict(M)"), ("map", "{k: v for k, v in M.items()}"), ("map", "{k: v[:] for k, v in M.items()}"), ("map", '{"a": R}'), ("map", "{str(len(r)): [len(r)] for r in A}"),
        ("box", "Box(A)"), ("box", "Box(A[:])"), ("box", "Box([r[:] for r in A])"), ("box", "Sub(A)"), ("box", "Copy(A)"), ("box", "B"), ("box", "Box(B.xs)"), ("box", "Box([R])"),
        ("row", "A[0]"), ("row", "A[-1]"), ("row", "pick(A)"), ("row", "first_of(M)"), ("row", "B.xs[0]"), ("row", "A[0][:]"), ("row", "A[0] + [1]"), ("row", "R"), ("row", "R[:]"), ("row", "(A[0] or [1])"), ("row", "next(rows_of(A))"), ("row", "[len(A)]")]
    kind, t = r.choice(ways) if r.random() < .25 or not have else r.choice(old)
    return kind, t

def fill(r, t, have):
    out = ""
    for i, c in enumerate(t):
        alone = (i == 0 or not (t[i - 1].isalnum() or t[i - 1] in "_\"'.")) and (i + 1 == len(t) or not (t[i + 1].isalnum() or t[i + 1] in "_\"'"))
        if c in "AMBR" and alone:
            n = pick_of(r, have, {"A": "rows", "M": "map", "B": "box", "R": "row"}[c])
            if n is None: return None
            out += n
        else: out += c
    return out

def program(seed):
    r = random.Random(seed); have, lines = [], []
    while len(have) < r.randint(3, 7) or not lines:
        kind, t = value(r, have); t = fill(r, t, have)
        if t is None: continue
        n = f"V{len(have)}"; lines.append(f"{n} = {t}"); have.append((n, kind))
        if r.random() < .25:
            s = fill(r, r.choice(["store(A, A[0])", "A.append(A[0])", "A[0] = R", "M[\"z\"] = A[0]", "B.xs.append(A[0])", "B.put(R)", "A.append([8])", "for r in A[:]: B.put(r)", "A.extend(A[:1])", "M.setdefault(\"q\", R)"]), have)
            if s: lines.append(s)
        if r.random() < .12:
            a = pick_of(r, have, "rows")
            if a: k = len(have); lines.append(f"V{k}, V{k + 1} = {a}[0], {a}[-1]"); have += [(f"V{k}", "row"), (f"V{k + 1}", "row")]
    task, kind = r.choice(have); read = {"rows": f"size({task})", "map": f"sum(len(v) for v in {task}.values())", "box": f"size({task}.xs)", "row": f"len({task})"}[kind]
    if r.random() < .3: read = {"rows": f"len({task}[0])", "map": f"len(first_of({task}))", "box": f"len({task}.get()[0])", "row": f"sum({task})"}[kind]
    changed, kind = r.choice([h for h in have if h[0] != task] or have)
    how = {"rows": [f"{changed}[0].append(7)", f"{changed}.append([7])", f"{changed}[-1][0] = 77", f"store({changed}, [7])", f"for r in {changed}: r.append(7)"], "map": [f"first_of({changed}).append(7)", f"{changed}[\"new\"] = [7]", f"for v in {changed}.values(): v.append(7)"],
        "box": [f"{changed}.xs[0].append(7)", f"{changed}.put([7])", f"{changed}.get()[0].append(7)"], "row": [f"{changed}.append(7)", f"{changed}[0] = 77"]}[kind]
    return "\n".join(lines), [h[0] for h in have], task, read, r.choice(how)

def cypra_text(seed):
    lines, _, _, read, change = program(seed)
    return f"{HEAD}{lines}\ndef work() -> int:\n    n = 0\n    for _ in range(3): n += {read}\n    return n\ndef change(): \n    {change}\ndef main():\n    t = spawn work()\n    change()\n    print(t.join() >= 0)\nmain()\n"

def python_text(seed):
    lines, names, task, read, change = program(seed)
    return f'''{HEAD}{lines}
def change():
    {change}
def reach(x, seen):
    if id(x) in seen or not isinstance(x, (list, dict, Box)): return seen
    seen[id(x)] = x
    for y in (x if isinstance(x, list) else x.values() if isinstance(x, dict) else [x.xs]): reach(y, seen)
    return seen
def look(x): return list(x) if isinstance(x, list) else list(x.items()) if isinstance(x, dict) else [x.xs]
def shallow(x): return [y if isinstance(y, (int, str)) else (y[0], id(y[1])) if isinstance(y, tuple) else id(y) for y in look(x)]
everything = {{}}
for v in [{", ".join(names)}]: reach(v, everything)
mine = set(reach({task}, {{}})); before = {{k: shallow(v) for k, v in everything.items()}}
{read}
change()
touched = {{k for k, v in everything.items() if shallow(v) != before[k]}}
print("race" if touched & mine else "safe")
'''

def main():
    a = sys.argv[1:]
    def option(name, default):
        if name not in a: return default
        i = a.index(name); v = a[i + 1]; del a[i:i + 2]; return v
    jobs, keep = int(option("-j", 4)), option("--keep", None)
    if len(a) < 3: sys.exit(__doc__)
    cypra = str(Path(a[0]).resolve()); keep = Path(keep) if keep else None
    if keep: keep.mkdir(parents=True, exist_ok=True)
    count = {"race refused": 0, "race ACCEPTED": 0, "safe accepted": 0, "safe refused": 0, "other": 0}
    with tempfile.TemporaryDirectory(prefix="rali", ignore_cleanup_errors=True) as d:
        env = dict(os.environ, CYPRA_CACHE=str(Path(d) / "cache"), PYTHONIOENCODING="utf-8", NO_COLOR="1")
        def one(seed):
            f = Path(d) / f"a{seed}.cyp"; t = cypra_text(seed); f.write_text(t, encoding="utf-8")
            try: want = subprocess.run([sys.executable, "-c", python_text(seed)], capture_output=True, text=True, timeout=60)
            except subprocess.TimeoutExpired: return seed, "other", "CPython does not come to an end", t
            if want.returncode: return seed, "other", "CPython: " + want.stderr[-300:], t
            got = subprocess.run([cypra, "check", str(f)], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600, env=env); says = got.stdout + got.stderr; w = want.stdout.strip()
            if not got.returncode: return seed, "race ACCEPTED" if w == "race" else "safe accepted", "", t
            if "spawned code uses the global variable" in says or "data race" in says: return seed, f"{w} refused", "", t
            return seed, "other", says[-400:], t
        with cf.ThreadPoolExecutor(jobs) as pool:
            for seed, k, why, t in pool.map(one, range(int(a[1]), int(a[1]) + int(a[2]))):
                count[k] += 1
                if k in ("race ACCEPTED", "other"): print(f"{seed}: {k} {why}", flush=True)
                if keep and k in ("race ACCEPTED", "other", "safe refused"): (keep / f"{k.split()[-1].lower()}{seed}.cyp").write_text(t, encoding="utf-8")
    safe = count["safe accepted"] + count["safe refused"]
    print(f"{sum(count.values())} programs: {count['race refused']} with a data race refused, {count['race ACCEPTED']} accepted; {count['safe accepted']} of {safe} without one accepted; {count['other']} not to be judged")
    sys.exit(bool(count["race ACCEPTED"]) or count["other"] * 5 > sum(count.values()))
if __name__ == "__main__": main()
