"""random_proofs.py CYPRA FIRST COUNT [-j JOBS] [--keep FOLDER] [--show]     does the compiler prove the independence of loops that nobody has shown it?

The loops are not taken from a list of known forms. They are put together at random from the statements of the language: assignments, conditions, `continue`, inner loops over ranges, lists,
enumerate and zip, while loops, functions, append, stores into places that are calculated from the counters, two places of one list at some distance, lists that are read as a whole, sums, products, minima, and variables that are or are not set anew in each round.

What is true is not asked of a person either. CPython runs the program with lists that write down every read and every store together with the round of the loop that does it, and variables that a
round reads before it has set them are found in the same way. Two rounds depend on one another when one of them stores what the other one reads or stores. That gives the truth for this run.

The compiler says with CYPRA_LANES=log for which loops it has a proof. Then
    * a loop with a proof whose rounds do depend on one another is an ERROR of the compiler, always, unless the test in front of the loop has refused it: so the results are compared as well;
    * `proved` counts the proof, also when the loop is then left to the C compiler because it is fast enough as it is;
    * a loop without a proof whose rounds are independent is a gap: allowed, but counted. The last line gives the share of the independent loops that have a proof."""
import collections, concurrent.futures as cf, os, random, re, subprocess, sys, tempfile
from pathlib import Path

class Maker:
    "one function with a loop over j whose rounds are looked at; everything in it is drawn by lot"
    def __init__(self, r):
        self.r, self.n, self.floats, self.lines, self.helpers, self.far = r, 0, [], [], [], r.random() < .6
    def name(self, p): self.n += 1; return f"{p}{self.n}"
    def number(self, idx, deep=0):
        "an expression that gives a float; idx: counters that may be used in places"
        r = self.r; k = r.random()
        if deep > 2 or k < .22: return r.choice(self.floats) if self.floats and r.random() < .7 else r.choice(["0.5", "2.0", "scale", "1.25"])
        if k < .55: return self.element(idx)
        a, b = self.number(idx, deep + 1), self.number(idx, deep + 1)
        if k < .85: return f"({a} {r.choice(['+', '-', '*', '*'])} {b})"
        if k < .90: return f"abs({a})"
        if k < .95: return f"{r.choice(['min', 'max'])}({a}, {b})"
        return f"({a} if {self.test(idx, deep + 1)} else {b})"
    def test(self, idx, deep=0): return f"{self.number(idx, deep + 1)} {self.r.choice(['<', '>', '<=', '!='])} {self.number(idx, deep + 1)}"
    def place(self, idx):
        r = self.r; i = r.choice(idx); k = r.random()
        return i if k < .8 else f"{i} + 1" if k < .87 else f"{i} - 1" if k < .92 else f"n - 1 - {i}" if k < .96 else str(r.randint(0, 2))
    def distance(self, idx):
        "a place in the long list z, at some distance from the round's own one"
        r = self.r; i = r.choice(idx); k = r.random()
        return i if k < .15 else f"{i} + by" if k < .35 else f"{i} + {r.choice([1, 1, 2, 9, 63, 64, 70])}" if k < .55 else f"{i} - 1" if k < .6 else f"2 * {i}" if k < .68 else f"2 * {i} + 1" if k < .8 else f"{i} + n" if k < .9 else f"n - 1 - {i}" if k < .94 else "by" if k < .97 else f"i * n + {i}"
    def element(self, idx):
        r = self.r; m = r.choice(["a", "b", "a", "b", "u", "w", "out", "c"]) if r.random() < .15 else r.choice(["a", "b", "u", "w"])
        if self.far and r.random() < .3: return f"z[{self.distance(idx)}]"
        if self.far and r.random() < .04: return r.choice(["sum(u)", "max(w)", "sum(z)", "min(out)", "(1.0 if u == w else 0.5)", "(2.0 if 0.5 in z else 1.0)"])
        if m in ("u", "w", "out"): return f"{m}[{self.place(idx)}]"
        return f"{m}[{self.place(idx + ['i'])}][{self.place(idx)}]"
    def block(self, idx, pad, depth, budget, inner):
        "some statements; new variables are only seen by the statements behind them"
        r = self.r; out = []; seen = len(self.floats)
        for _ in range(budget):
            k = r.random()
            if k < .26:
                v = self.name("t"); out.append(f"{pad}{v} = {self.number(idx)}"); self.floats.append(v)
            elif k < .46 and self.floats:
                v = r.choice(self.floats); out.append(f"{pad}{v} {r.choice(['+=', '+=', '-=', '*='])} {self.number(idx)}" if r.random() < .7 else f"{pad}{v} = {self.number(idx)}")
            elif k < .56 and self.floats:
                v = r.choice(self.floats); out.append(f"{pad}if {self.test(idx)}: {v} = {self.number(idx)}")
                if r.random() < .4: out.append(f"{pad}else: {v} += {self.number(idx)}")
            elif k < .61 and inner and len(out): out.append(f"{pad}if {self.test(idx)}: continue")
            elif k < .66: out.append(f"{pad}count += {r.choice([1, 1, 2])}")
            elif k < .70 and not inner:
                f = self.name("help"); self.helpers.append(f"def {f}(p: float, q: float) -> float: return {r.choice(['p * q + 1.0', 'p - q * 0.5', 'abs(p) + q'])}"); v = self.name("t"); out.append(f"{pad}{v} = {f}({self.number(idx)}, {self.number(idx)})"); self.floats.append(v)
            elif depth < 2: out += self.loop(idx, pad, depth)
            else:
                v = self.name("t"); out.append(f"{pad}{v} = {self.number(idx)}"); self.floats.append(v)
        del self.floats[seen:]
        return out or [f"{pad}pass"]
    def loop(self, idx, pad, depth):
        r = self.r; k = self.name("k"); s = self.name("s"); how = r.random(); front = [f"{pad}{s} = {r.choice(['0.0', '1.0', '1e9'])}"] if r.random() < .85 or not self.floats else []
        if front: self.floats.append(s)
        else: s = r.choice(self.floats)
        seen = len(self.floats)
        if how < .5: head = [f"{pad}for {k} in range({r.choice(['n', 'n', 'n - 1', '1, n', '0, n, 2', 'j'])}):"]; more = []
        elif how < .65:
            x = self.name("x"); head = [f"{pad}for {k}, {x} in enumerate({r.choice(['u', 'w', 'a[i]', 'b[j]'])}):"]; more = [x]
        elif how < .8:
            x, y = self.name("x"), self.name("x"); head = [f"{pad}for {k}, ({x}, {y}) in enumerate(zip({r.choice(['u', 'a[i]'])}, {r.choice(['w', 'b[j]', 'b[i]'])})):"]; more = [x, y]
        else: head = [f"{pad}{k} = 0", f"{pad}while {k} < n:"]; more = []
        self.floats += more
        body = [z for z in self.block(idx + [k], pad + "    ", depth + 1, r.randint(1, 2), how < .8)]
        body.append(f"{pad}    {s} {r.choice(['+=', '+=', '-='])} {self.number(idx + [k])}")
        if how >= .8: body.append(f"{pad}    {k} += 1")
        del self.floats[seen:]
        return front + head + body
    def function(self, name):
        r = self.r; start = [f"g{z}" for z in range(r.randint(0, 2))] if r.random() < .3 else []; self.floats = list(start)
        body = self.block(["j"], " " * 12, 0, r.randint(1, 3), True); value = self.number(["j"])
        # what a round leaves behind: the variables set at the end of its own block are gone, so that the last statements are written with them in sight
        names = sorted(set(re.findall(r"^ {12}(?:for .*|while .*|if .*|else.*)?([ts]\d+) = ", "\n".join(body), re.M))); self.floats = names + start; value = self.number(["j"]) if not names or r.random() < .2 else f"{r.choice(names)} {r.choice(['+', '*', '-'])} {self.number(['j'])}"
        store = r.choice(["c[i][j] = V", "c[i][j] = V", "c[i][j] = V", "c[i][j] += V", "out[j] = V", "line.append(V)", "line.append(V)", "c[j][i] = V", "c[i][n - 1 - j] = V", "out[0] += V", "c[i][j] = V\n            out[j] = V"]).replace("V", value)
        if self.far and r.random() < .75: store = r.choice(["z[D] = V", "z[j] = V", "z[2 * j] = V", "z[j] = V\n            z[D] = V + 1.0", "z[2 * j] = V\n            z[2 * j + 1] = V", "z[D] += V", "out[j] = z[D]\n            z[j] = V", "z[j] = V\n            out[j] = z[D]", "line.append(V)\n            z[j] = V", "c[i][j] = V + c[i - 1][j]"]).replace("D", self.distance(["j"])).replace("V", value)
        order = r.choice(["for j in range(n):"] * 6 + ["for j in range(1, n - 1):", "for j in range(n - 1, -1, -1):"])
        return "\n".join(self.helpers + [f"def {name}(a: list[list[float]], b: list[list[float]], c: list[list[float]], u: list[float], w: list[float], out: list[float], z: list[float], by: int, n: int, scale: float) -> float:", "    line: list[float] = []", "    count = 0"] + [f"    {g} = 0.25" for g in start]
                         + ["    for i in range(min(n, 4)):", f"        {order}"] + body + [f"            {store}"] + [f"    return sum(line) * 1.0 + count" + "".join(f" + {g}" for g in start)])

HEAD = '''def matrix(n: int, seed: int) -> list[list[float]]: return [[((i * 7919 + j * 104729 + seed * 31) % 2003 - 1001) / 512.0 for j in range(n)] for i in range(n)]
def code(m: list[list[float]]) -> int:
    h = len(m)
    for row in m:
        for v in row:
            for ch in str(v): h = (h * 31 + ord(ch)) % 1000000007
    return h
'''
def program(seed):
    r = random.Random(f"proofs {seed}"); out = []; runs = []
    for k in range(4):
        out.append(Maker(r).function(f"work{k}")); trap = r.random()
        deep = out[-1].count('        for k') + out[-1].count('while k'); deep = re.search(r'^ {20}(for|while) ', out[-1], re.M)
        for n in [r.choice([9, 16]), r.choice([33, 40]) if deep else r.choice([40, 70])]:
            runs += [f"def run{k}_{n}() -> None:", f"    a, b, c = matrix({n}, 1), matrix({n}, 2), matrix({n}, 3)", f"    u, w, out, z = matrix({n}, 4)[0], matrix({n}, 5)[1], matrix({n}, 6)[2], matrix({5 * n + 80}, 7)[3]"]
            runs += ["    " + z for z in ([f"b[{n // 2}] = c[1]"] if trap < .08 else ["c[2] = c[3]"] if trap < .14 else ["out = a[1]"] if trap < .2 else ["w = out"] if trap < .25 else ["out = z"] if trap < .32 else ["w = z"] if trap < .36 else [])]
            runs += ["    try: print('value', work%d(a, b, c, u, w, out, z, %d, %d, 0.75))" % (k, r.choice([1, 2, 8, 63, 64, 65, n, n - 1, 2 * n, -1]), n), "    except IndexError: print('IndexError')", "    print(code(a), code(b), code(c), code([u, w, out, z]))", f"run{k}_{n}()"]
    return HEAD + "\n".join(out) + "\n" + "\n".join(runs) + "\n"

# ---- the truth: which rounds of the loop over j depend on one another when CPython runs it
SPY = '''
import collections
class Spy(list):
    def __init__(self, x): super().__init__(x)
    def __getitem__(self, i):
        if NOW[0] is not None and isinstance(i, int): note(("e", id(self), i % len(self) if self else 0), False)
        return super().__getitem__(i)
    def __setitem__(self, i, v):
        if NOW[0] is not None: note(("e", id(self), i % len(self) if self else 0), True)
        super().__setitem__(i, v)
    def __iter__(self):
        for i in range(len(self)): yield self[i]
    def __eq__(self, x): return list(self) == list(x)
    def __contains__(self, x): return x in list(self)
    __hash__ = None
NOW = [None]; LOG = {}; BAD = set()
def note(what, store):
    f, turn, j = NOW[0]; at = LOG.setdefault((f, turn), {}).setdefault(what, [set(), set()]); at[store].add(j)
    if len(at[1]) > 1 or at[1] and at[0] - at[1]: BAD.add(f)
'''
def truth(text):
    "names of the functions whose rounds over j depend on one another through elements of lists or through variables"
    import ast
    tree = ast.parse(text); funcs = [f for f in tree.body if isinstance(f, ast.FunctionDef) and f.name.startswith("work")]; carried = set()
    for f in funcs:
        outer = next(s for s in f.body if isinstance(s, ast.For)); loop = outer.body[0]
        # a variable that a round reads before it has set it in every case, and that some round sets: only counted (`count += 1`) does no harm
        names = {x.id for x in ast.walk(ast.Module(loop.body, [])) if isinstance(x, ast.Name) and isinstance(x.ctx, ast.Store)} - {"count"}
        loop.body.insert(0, ast.parse(f"NOW[0] = ({f.name!r}, i, j)").body[0]); outer.body.append(ast.parse("NOW[0] = None").body[0])
        class Watch(ast.NodeTransformer):
            def visit_Name(self, x):
                if x.id not in names: return x
                return x
        loop.body.insert(1, ast.parse(f"FRESH.clear()").body[0])
        class Reads(ast.NodeTransformer):
            def visit_Name(self, x): return ast.parse(f"seen({f.name!r}, {x.id!r}, {x.id})", mode="eval").body if x.id in names and isinstance(x.ctx, ast.Load) else x
            def visit_Assign(self, s): s.value = self.visit(s.value); s.targets = [t if isinstance(t, ast.Name) else self.visit(t) for t in s.targets]; return [s] + [ast.parse(f"FRESH.add({t.id!r})").body[0] for t in s.targets if isinstance(t, ast.Name)]
            def visit_AugAssign(self, s):
                if isinstance(s.target, ast.Name) and s.target.id in names: s = ast.Assign([ast.Name(s.target.id, ast.Store())], ast.BinOp(ast.Name(s.target.id, ast.Load()), s.op, s.value)); return self.visit_Assign(s)
                s.value = self.visit(s.value); return s
            def visit_For(self, s):
                s.iter = self.visit(s.iter); s.body = [ast.parse(f"FRESH.update({[x.id for x in ast.walk(s.target) if isinstance(x, ast.Name)]!r})").body[0]] + [z for b in s.body for z in (lambda v: v if isinstance(v, list) else [v])(self.visit(b))]; return s
        w = Reads(); loop.body = loop.body[:2] + [z for b in loop.body[2:] for z in (lambda v: v if isinstance(v, list) else [v])(w.visit(b))]
    code = ast.unparse(ast.fix_missing_locations(tree)); code = re.sub(r"matrix\((\d+), (\d+)\)", r"[Spy(r) for r in matrix(\1, \2)]", code)
    more = SPY + '''
FRESH = set()
def seen(f, name, v):
    if NOW[0] is not None and name not in FRESH: BAD.add(f)
    return v
'''
    return more + code + "\nimport sys\nprint('DEPENDS', *sorted(BAD), file=sys.stderr)\n"

def main():
    a = sys.argv[1:]
    def option(name, default):
        if name not in a: return default
        i = a.index(name); v = a[i + 1]; del a[i:i + 2]; return v
    jobs, keep = int(option("-j", 4)), option("--keep", None); show = "--show" in a; a = [x for x in a if x != "--show"]
    if len(a) < 3: sys.exit(__doc__)
    cypra = str(Path(a[0]).resolve()); keep = Path(keep) if keep else None; bad = done = slow = 0; tally = collections.Counter(); gaps = collections.Counter()
    if keep: keep.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="rprf", ignore_cleanup_errors=True) as d:
        def one(seed):
            t = program(seed); f = Path(d) / f"p{seed}.cyp"; f.write_text(t, encoding="utf-8"); spy = Path(d) / f"p{seed}_spy.py"; spy.write_text(truth(t), encoding="utf-8")
            run = lambda c, limit=900, **more: subprocess.run(c, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=limit, stdin=subprocess.DEVNULL, env=dict(os.environ, CYPRA_CACHE=str(Path(d) / "cache"), **more))
            # some programs take CPython minutes: these say nothing about the compiler, and the end of the run tells how many they were
            try: want, says = run([sys.executable, str(f)], 120), run([sys.executable, str(spy)], 120)
            except subprocess.TimeoutExpired: return seed, t, None, {}, {}
            if want.returncode or says.returncode: return seed, t, "CPython: " + (want.stderr + says.stderr)[-400:], {}, {}
            depends = set(re.findall(r"work\d", says.stderr.split("DEPENDS")[-1])); exe = str(f.with_suffix(".exe")); b = run([cypra, "build", str(f), "-o", exe], CYPRA_LANES="log")
            if b.returncode: return seed, t, "refused: " + (b.stdout + b.stderr)[-500:], {}, {}
            proved = set(re.findall(r"lanes: proved (work\d) j\b", b.stderr)); why = dict(re.findall(r"lanes: (work\d) j: (.*)", b.stderr))
            got = run([exe]); w, g = want.stdout.splitlines(), got.stdout.splitlines(); i = next((i for i in range(max(len(w), len(g))) if w[i:i + 1] != g[i:i + 1]), None); os.unlink(exe)
            state = {k: ("depends" if k in depends else "independent", k in proved) for k in ("work0", "work1", "work2", "work3")}
            return seed, t, "" if i is None and not got.returncode else f"exit {got.returncode}, line {i}\n  python {w[i:i + 1] if i is not None else ''}\n  here   {g[i:i + 1] if i is not None else ''} {got.stderr[-200:]}", state, why
        with cf.ThreadPoolExecutor(jobs) as pool:
            for f in cf.as_completed([pool.submit(one, s) for s in range(int(a[1]), int(a[1]) + int(a[2]))]):
                seed, t, what, state, why = f.result()
                if what is None: slow += 1; print(f"{seed}: takes CPython too long, left out", flush=True); continue
                done += 1; bad += bool(what)
                for k, s in state.items():
                    tally[s] += 1
                    if s == ("independent", False): gaps[why.get(k, "not said")] += 1; show and print(f"{seed} {k}: independent, but {why.get(k, 'not said')}")
                if what: print(f"{seed}: {what}", flush=True)
                if what and keep: (keep / f"f{seed}.cyp").write_text(t, encoding="utf-8")
    yes, no = tally[("independent", True)], tally[("independent", False)]
    for w, n in gaps.most_common(12): print(f"  {n:4} without a proof: {w}")
    print(f"{done} programs, {sum(tally.values())} loops: {tally[('depends', False)] + tally[('depends', True)]} depend on themselves ({tally[('depends', True)]} of them only for this input: the test in front of the loop decides), {yes + no} are independent, "
          f"{yes} of them proved = {100 * yes / max(yes + no, 1):.0f}%; {bad} results differ" + (f"; {slow} programs left out, too long for CPython" if slow else "")); sys.exit(bad > 0 or slow > done)
if __name__ == "__main__": main()
