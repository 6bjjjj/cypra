"""Random programs that store integers in lists and fields in every way there is: through other names, dictionaries, tuples, conditions, results of functions, closures,
parts and copies, and that then compute with what they read. What the compiler believes about the numbers in lists and fields must hold for all of them.
Every program is run by CPython and twice by the compiler: as usual, and with CYPRA_LISTS=check, where the program itself tests everything that was found out about it.

usage: python tests/tools/random_numbers.py COMPILER FIRST_SEED END_SEED [FUNCTIONS] [--native]        needs CYPRA_STD; stops at the first difference and keeps that program"""
import os, random, subprocess, sys, tempfile
try: import resource; resource.setrlimit(resource.RLIMIT_DATA, (4 << 30, 4 << 30))        # a program that goes wrong must not take the memory of the machine
except ImportError: pass

HEAD = '''from collections import defaultdict
from dataclasses import dataclass
class Item:
    def __init__(self, n: int, kind: int = 3) -> None:
        self.n = n
        self.kind = kind
        self.xs: list[int] = [n & 7, 1, 2]
        self.used = 0
    def me(self) -> "Item": return self
    def list(self) -> list[int]: return self.xs
    def put(self, v: int) -> None: self.n = v
class More(Item):
    def __init__(self, n: int) -> None:
        super().__init__(n % 9, 5)
        self.extra = n
@dataclass
class Pair:
    a: int
    b: int = 6
class World:
    def __init__(self) -> None:
        self.xs: list[int] = [1, 2, 3, 0]
        self.ys: list[int] = [0] * 8
        self.zs: list[int] = [k * 3 for k in range(5)]
        self.grid: list[list[int]] = [[0] * 4 for _ in range(3)]
        self.items: list[Item] = [Item(4), More(12), Item(2, 1)]
        self.pairs: list[Pair] = [Pair(1), Pair(2, 3)]
        self.by_name: dict[str, list[int]] = {"p": [5], "q": [6, 7]}
        self.by_number: defaultdict[int, list[int]] = defaultdict(list)
        self.table: list[int] = [k * k % 61 for k in range(64)]
        self.names: list[str] = [f"n{k}" for k in range(5)]
        self.parts: list[float] = [k / 2 for k in range(4)]
        self.n = 1
def pick(w: World, k: int) -> list[int]:
    if k % 3 == 0: return w.xs
    if k % 3 == 1: return w.items[k % 2].xs
    return w.grid[k % 3]
def two(w: World) -> tuple[list[int], list[int]]: return (w.ys, w.zs)
def add_to(xs: list[int], v: int, most: int = 40) -> int:
    if len(xs) < most: xs.append(v)
    return len(xs)
def every(xs: list[int]):
    for x in xs: yield x
'''

def program(seed, functions=30):
    r = random.Random(seed); out = [HEAD]
    for f in range(functions):
        def num(k=2):
            q = r.random()
            if k == 0 or q < .3: return r.choice(["a", "b", "n", str(r.randrange(-9, 70)), "w.n", "len(xs)", f"i{r.randrange(2)}"])
            if q < .5: return element()
            if q < .6: return r.choice(["w.items[a % 3].n", "w.items[b % 3].kind", "it.used", "p.a", "p.b", "w.items[n % 3].me().n"])
            o = r.choice(["+", "-", "*", "&", "|", "^", "+", "-"]); x, y = num(k - 1), num(k - 1)
            return f"({x} {o} {y})" if o != "*" else f"({x} * {r.randrange(-4, 6)})"
        def small(): return f"{num(1)} & {r.choice([3, 7, 15, 63])}"
        def lists(): return r.choice(["xs", "ys", "w.xs", "w.ys", "w.zs", "w.grid[a % 3]", "w.grid[i0 % 3]", "w.items[b % 3].xs", "it.xs", "it.me().xs", "it.list()", "pick(w, a)", "pick(w, i1)", "two(w)[1]", "both[0]", "(xs if a % 2 else w.zs)", "[w.xs, ys][b % 2]",
            "w.by_name['p']", "w.by_name.setdefault('r', [])", "w.by_name.get('s', w.zs)", "w.by_number[a % 4]", "w.by_number.setdefault(b % 5, [])", "(zs := pick(w, b))", "mine"])
        def element():
            l = r.choice(["xs", "ys", "w.xs", "w.zs", "w.table", "mine", "it.xs"]); return r.choice([f"(({l}[0] if {l} else 0))", f"({l}[a % len({l})] if len({l}) > 0 else 5)", f"w.table[{small()}]", f"(max({l}) if {l} else -2)", f"({l}[-1] if len({l}) else 1)"])
        def named():           # an assignment cannot stand behind the `in` of a comprehension
            while ":=" in (l := lists()): pass
            return l
        def some(): return r.choice([lists(), f"[{num(1)}, {num(1)}]", f"[x + {r.randrange(5)} for x in {named()}]", "[0] * 3", f"{lists()}[:2]", f"list(every({lists()}))", f"{lists()} + [{num(1)}]", f"sorted({lists()})", f"{lists()}.copy()", "[]"])
        def block(ind, depth):
            p = "    " * ind; B = []
            for _ in range(r.randrange(2, 5)):
                q = r.random(); l = lists()
                if q < .16: B.append(f"{p}{l}.append({num()})")
                elif q < .28: B.append(f"{p}{r.choice(['t', 't', 'xs', 'ys', 'mine'])} = {l}"); B += [f"{p}if len(t) > 0: t[{r.choice(['0', '-1', 'a % len(t)', 'i0 % len(t)'])}] {r.choice(['=', '=', '+=', '-=', '^=', '|='])} {num()}"]
                elif q < .33: B += [f"{p}t = {l}"]; B.append(f"{p}if len(t) < 30: t.{r.choice(['extend(', 'insert(0, '])}".replace("extend(", "extend(" + some() + ")").replace("insert(0, ", f"insert(0, {num()})"))
                elif q < .37: B += [f"{p}t = {l}", f"{p}if len(t) < 30: t[:{r.randrange(3)}] = {some()}"]
                elif q < .41: B += [f"{p}t = {l}", f"{p}if len(t) > 1: t[0], t[-1] = t[-1], t[0]"]
                elif q < .45: B.append(f"{p}n = add_to({l}, {num()})")
                elif q < .49: B.append(f"{p}{r.choice(['it.n', 'w.items[a % 3].kind', 'it.me().used', 'p.a', 'p.b', 'w.pairs[b % 2].a', 'w.n'])} {r.choice(['=', '=', '+=', '^=', '-='])} {num()}")
                elif q < .52: B.append(p + r.choice([f"w.items[a % 3].put({num()})", f"w.items.append(Item({num()}, {small()}))", f"w.pairs.append(Pair({num()}))", f"it = w.items[{small()} % len(w.items)]", "p = w.pairs[b % len(w.pairs)]", f"w.xs = {some()}", f"mine = {some()}", "note(n)"]))
                elif q < .60 and depth: B.append(f"{p}if {num()} {r.choice(['<', '>', '=='])} {num()}:"); B += block(ind + 1, depth - 1)
                elif q < .70 and depth: i = r.randrange(2); B.append(f"{p}for i{i} in {r.choice(['range(3)', 'range(a % 5)', 'w.xs[:4]', 'every(w.zs[:3])', '(1, 2, 5)'])}:"); B += block(ind + 1, depth - 1)
                elif q < .78: B.append(f"{p}total += {l}[{r.choice(['0', '-1', 'a', 'i1', small()])}] * {r.randrange(1, 5)}")
                elif q < .84: B.append(f"{p}total += w.table[{num(1)}] << {r.randrange(4)}")
                elif q < .87: B.append(p + r.choice(["if w.names[a % 5] == 'n1': n += 3", "total += len(w.names[b % 5]) + int(w.parts[a % 4] * 2)", f"w.names = [w.names[(k + 1) % 5] for k in range(5)]", f"it = [Item({num(1)}), it][a % 2]"]))
                else: B.append(f"{p}total = (total * 3 + {num()}) % 1000003")
            return B
        out.append(f"def f{f}(w: World, a: int, b: int) -> int:\n    n, i0, i1, total = 2, 0, 1, 0\n    xs, ys = w.xs, w.ys\n    mine: list[int] = []\n    t = mine\n    zs = w.zs\n    it, p, both = w.items[1], w.pairs[0], two(w)\n    def note(k: int) -> None: xs.append(k % 1000)\n"
                   + "\n".join(block(1, 3)) + "\n    return total + sum(mine) + len(zs)")
    out.append('''def show(w: World) -> int:
    n = w.n
    for l in [w.xs, w.ys, w.zs] + w.grid + [i.xs for i in w.items] + [w.by_name[k] for k in sorted(w.by_name)] + [w.by_number[k] for k in sorted(w.by_number)]:
        for x in l: n = (n * 31 + x) % 1000000007
    for i in w.items: n = (n * 7 + i.n * 3 + i.kind + i.used) % 1000000007
    for p in w.pairs: n = (n * 7 + p.a * 3 + p.b) % 1000000007
    return n
def run(name: str, f, rounds: int) -> None:
    w = World()
    for k in range(rounds):
        try: r = f(w, k, k * 5 % 7)
        except IndexError: r = -1
        w.n %= 1000003
        for l in [w.xs, w.ys, w.zs] + w.grid + [i.xs for i in w.items]:
            for i in range(len(l)):
                if abs(l[i]) > 1 << 40: l[i] %= 9999991
        for i in w.items: i.n, i.kind, i.used = i.n % 100003, i.kind % 100003, i.used % 100003
        for p in w.pairs: p.a, p.b = p.a % 100003, p.b % 100003
        print(name, k, r, show(w))''')
    out += [f"run('f{f}', f{f}, 5)" for f in range(functions)]
    return "\n".join(out) + "\n"

if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if not x.startswith("--")]
    if len(a) < 3: sys.exit(__doc__)
    more = ["--native"] if "--native" in sys.argv else []; d = tempfile.mkdtemp(prefix="random_numbers")
    for seed in range(int(a[1]), int(a[2])):
        p = os.path.join(d, f"r{seed}.cyp"); open(p, "w", newline="\n").write(program(seed, int(a[3]) if len(a) > 3 else 30))
        want = subprocess.run([sys.executable, "-c", "import sys; exec(compile(open(sys.argv[1]).read(), sys.argv[1], 'exec'))", p], capture_output=True, text=True)
        if want.returncode: sys.exit(f"seed {seed}: CPython fails: {want.stderr[-300:]} {p}")
        for mode in ("on", "check"):
            got = subprocess.run([a[0], "run", *more, p], capture_output=True, text=True, stdin=subprocess.DEVNULL, env=dict(os.environ, CYPRA_LISTS=mode))
            if got.returncode or got.stdout != want.stdout:
                x, y = want.stdout.split("\n"), got.stdout.split("\n"); k = next((i for i, (u, v) in enumerate(zip(x, y)) if u != v), min(len(x), len(y)))
                sys.exit(f"seed {seed}, CYPRA_LISTS={mode}: DIFFERENT, {p}\n  CPython: {x[k:k + 1]}\n  Cypra:    {y[k:k + 1]}\n{got.stderr[-900:]}")
        os.remove(p); print(f"seed {seed}: the same, {want.stdout.count(chr(10))} lines", flush=True)
    os.rmdir(d)
