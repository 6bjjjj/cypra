"""random_races.py CYPRA FIRST COUNT [-j N] [--keep FOLDER]: loops with random bodies, most of them with something that iterations share

As a `parallel for` a loop may be refused; one that is accepted has to leave everything as the ordinary loop does, in three runs with eight threads. As an ordinary loop it is built
twice, with --cores and without, and both programs have to print the same."""
import concurrent.futures as cf, os, random, subprocess, sys, tempfile
from pathlib import Path

HEAD = '''struct P:
    n: int
    def bump(self): self.n += 1
    def add(self, k: int): self.n = (self.n * 3 + k) % 1000003
    def value(self) -> int: return self.n * 2
class Box:
    n: int = 0
    def __init__(self, xs: list[int]): self.xs = xs
    def bump(self): self.n += 1
    def total(self) -> int: return sum(self.xs) + self.n
class Big(Box):
    def bump(self): self.xs[0] += 1
SEEN: list[int] = [0] * 8
COUNT = P(0)
WEIGHTS = [3, 1, 4, 1, 5, 9, 2, 6]
def busy(k: int) -> int:
    s = k
    for _ in range(12): s = (s * 1103515245 + 12345) % 2147483648
    return s % 1000
def note(k: int) -> int:
    SEEN[k % 8] += 1
    return SEEN[k % 8]
def count_up() -> int:
    COUNT.bump()
    return COUNT.n
def first(xs: list[int]) -> int: return xs[0]
def grow(xs: list[int], k: int) -> int:
    xs.append(k)
    return len(xs)
def sum_to(xs: list[int], k: int) -> int: return sum(xs[:k % 5 + 1])
class State:
    def __init__(self, n: int):
        self.out = [0] * n
        self.src = [i * 7 % 13 for i in range(n)]
        self.pts = [P(i) for i in range(n)]
        self.tps = [(P(i), i) for i in range(n)]
        self.rows = [[i, i + 1, 2] for i in range(n)]
        self.boxes = [Box([i, 1]) if i % 2 == 0 else Big([i, 2]) for i in range(n)]
        self.table = {i: i * i % 17 for i in range(n)}
        self.box = Box([1, 2, 3])
        self.total = 0
    def show(self) -> int:
        h = self.total % 1000003 + self.box.total() % 1000003 * 31
        for i in range(len(self.out)): h = (h * 1009 + self.out[i] % 1000003 * 7 + self.pts[i].n % 1000003 * 5 + self.tps[i][0].n % 1000003 * 3 + self.boxes[i].total() % 1000003) % 1000000007
        for r in self.rows:
            for x in r: h = (h * 31 + x % 1000003) % 1000000007
        for k, v in self.table.items(): h = (h * 37 + k * (v % 1000003)) % 1000000007
        return h + sum(SEEN) + COUNT.n
'''
FINE = ["out[i] = {e}", "out[i] += {e}", "total += {e}", "total += src[i] + {e}", "pts[i].bump()", "pts[i].add({e})", "pts[i].n += {e}", "tps[i][0].n += {e}", "tps[i][0].bump()", "own = [i, {e}]; own.append(i); total += len(own) + own[1]",
    "b = Box([i]); b.bump(); total += b.total()", "q = P(i); q.add({e}); total += q.value()", "d = {{i: {e}}}; d[i + 1] = 2; total += len(d) + d[i]", "t = f\"{{i}}:{{ {e} }}\"; total += len(t)", "out[i] = max(src[i], {e})",
    "total += sum([x * 2 for x in [i, {e}]])", "z = (P(i), 1); z[0].bump(); total += z[0].n", "w = [r[:] for r in [WEIGHTS]]; w[0][1] += i; total += w[0][1]", "if {e} > 400: out[i] += 5", "for k in range(3): out[i] += k * src[i]"]
SHARED = ["rows[0].append(i)", "rows[i % 3][0] += 1", "pts[(i * 7) % n].bump()", "pts[0].n += 1", "tps[0][0].bump()", "box.bump()", "box.n += {e}", "box.xs[0] += 1", "boxes[i].bump()", "boxes[i // 2].bump()", "table[i] = {e}", "table[0] += 1", "out[(i * 3) % n] += 1", "out[i - 1] += 1",
    "out[i] = out[i - 1] + 1", "out[i] = note({e})", "total += count_up()", "total += grow(rows[1], i)", "total += grow(rows[i], i)", "r = rows[i]; r[0] += {e}", "r = rows[i % 2]; r.append(1)", "last = src; last[i] += 1; total += last[i]", "for r in rows[:2]: r[0] += 1",
    "v = box; v.n += 1", "m = max(boxes[:3], key=lambda x: x.n); m.n += 1", "src[i], out[i] = out[i], src[i]", "k = [box, boxes[i]][i % 2]; k.n += 1", "WEIGHTS[0] += 1" ]
READ = ["busy(i)", "src[i]", "src[(i * 5 + 1) % n]", "WEIGHTS[i % 8]", "first(rows[i])", "first(rows[(i + 3) % n])", "sum_to(src, i)", "box.total()", "table[i]", "pts[(i + 1) % n].value()", "boxes[i].total()", "len(rows[i])", "(i * i) % 11", "out[i] % 9", "tps[(i + 2) % n][1]"]

def body(seed):
    r = random.Random(seed); out = []
    for _ in range(r.randint(1, 4)): out.append(r.choice(FINE))
    if r.random() < .4: out.insert(r.randint(0, len(out)), r.choice(SHARED))
    return [x.format(e=r.choice(READ)) for x in out], r.choice(["", "", "", "same"])

NAMES = "out, src, pts, tps, rows, boxes, table, box"
def function(name, loop, lines, tail):
    text = "\n".join("        " + p.strip() for l in lines for p in (l.split("; ") if not l.startswith(("for ", "if ")) else [l]))
    return f"def {name}(s: State, n: int):\n" + "".join(f"    {v} = s.{v}\n" for v in NAMES.split(", ")) + tail + f"    total = 0\n    {loop} i in range(n):\n{text}\n    s.total += total\n"

def program(seed, parallel):
    lines, same = body(seed); tail = "    src = out\n" if same else ""
    a = function("plain", "for", lines, tail)
    b = function("shared", "parallel for" if parallel else "for", lines, tail)
    return HEAD + a + (b if parallel else "") + f'''def reset():
    for i in range(8): SEEN[i] = 0
    for i, x in enumerate([3, 1, 4, 1, 5, 9, 2, 6]): WEIGHTS[i] = x
    COUNT.n = 0
def run(which: int, n: int) -> str:
    reset()
    s = State(n)
    try: {"plain(s, n) if which == 0 else shared(s, n)" if parallel else "plain(s, n)"}
    except RuntimeError as e: return "other name" if "under another name" in str(e) else "RuntimeError"
    except (IndexError, KeyError, ZeroDivisionError) as e: return type(e).__name__
    return str(s.show())
def main():
    for n in [1, 7, 400, 3000]:
        a = run(0, n)
        {"for _ in range(3):" if parallel else "if True:"}
            b = {"run(1, n)" if parallel else "a"}
            print(n, {'"same" if a == b or b == "other name" else f"DIFFERENT {a} {b}"' if parallel else "a"})
main()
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
    count = {k: 0 for k in ("refused", "right", "WRONG", "other", "cores right", "cores WRONG", "cores other")}
    with tempfile.TemporaryDirectory(prefix="rrac", ignore_cleanup_errors=True) as d:
        env = dict(os.environ, CYPRA_CACHE=str(Path(d) / "cache"), PYTHONIOENCODING="utf-8", NO_COLOR="1", CYPRA_THREADS="8", CY_SHARE="2"); exe = ".exe" if os.name == "nt" else ""
        def sh(*c): return subprocess.run([str(x) for x in c], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=900, env=env)
        def one(seed):
            res = []; f = Path(d) / f"r{seed}.cyp"; t = program(seed, True); f.write_text(t, encoding="utf-8"); c = sh(cypra, "check", f)
            if c.returncode: res.append(("refused" if "data race" in c.stderr + c.stdout else "other", (c.stderr + c.stdout)[-300:], t))
            else:
                x = f.with_suffix(exe or ".bin"); b = sh(cypra, "build", f, "-o", x); g = sh(x) if not b.returncode else b
                res.append(("WRONG" if "DIFFERENT" in g.stdout or g.returncode else "right", (g.stdout + g.stderr)[-300:], t))
            t = program(seed, False); f = Path(d) / f"c{seed}.cyp"; f.write_text(t, encoding="utf-8"); got = []
            for k in ([], ["--cores"]):
                x = Path(d) / f"c{seed}{len(k)}{exe or '.bin'}"; b = sh(cypra, "build", *k, f, "-o", x)
                if b.returncode: return seed, res + [("cores other", (b.stderr + b.stdout)[-300:], t)]
                got.append(sh(x).stdout)
            res.append(("cores right" if got[0] == got[1] and got[0] else "cores WRONG", f"{got}"[-400:], t)); return seed, res
        with cf.ThreadPoolExecutor(jobs) as pool:
            for seed, v in pool.map(one, range(int(a[1]), int(a[1]) + int(a[2]))):
                for k, why, t in v:
                    count[k] += 1
                    if "WRONG" in k or "other" in k: print(f"{seed}: {k}: {why}", flush=True)
                    if keep and ("WRONG" in k or "other" in k): (keep / f"{k.replace(' ', '_').lower()}{seed}.cyp").write_text(t, encoding="utf-8")
    print(f"parallel for: {count['refused']} refused, {count['right']} accepted and right, {count['WRONG']} accepted and WRONG, {count['other']} not to be judged; --cores: {count['cores right']} right, {count['cores WRONG']} WRONG, {count['cores other']} not to be judged")
    sys.exit(bool(count["WRONG"] or count["cores WRONG"]) or (count["other"] + count["cores other"]) * 5 > int(a[2]))
if __name__ == "__main__": main()
