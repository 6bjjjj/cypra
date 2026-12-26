"""Random programs with loops over lists, tables, objects, queues and caches, for the look-ahead of loops (cgen/ahead.rs), which is switched on for every
loop here, also for short ones. Every program is run by CPython and by Cypra, as usual and with a collection after every 4096 bytes; a single
difference is an error of the compiler. With `off` the same programs run without it, which tells whose error it is.

usage: python tests/tools/random_ahead.py CYPRA FIRST_SEED END_SEED [-j N] [off] [-k]        needs CYPRA_STD; -k keeps all programs"""
import concurrent.futures as cf, os, random, subprocess, sys, tempfile
from pathlib import Path
HEAD = '''from collections import deque, defaultdict, OrderedDict
from dataclasses import dataclass
@dataclass
class Pt:
    x: int
    s: str
    def twice(self) -> int: return self.x * 2
class Node:
    def __init__(self, val: int, name: str):
        self.val = val
        self.name = name
        self.next: Node | None = None
        self.kids: list[Node] = []
        self.table: dict[int, int] = {}
    def get(self) -> int: return self.val
    def deep(self) -> int:
        if self.next is None: return self.val
        return self.next.val
class Box(Node):
    def __init__(self, val: int, name: str, extra: int):
        super().__init__(val, name)
        self.extra = extra
        self.other: Box | None = None
    def get(self) -> int: return self.val + self.extra
def step(r: int) -> int: return (r * 1103515245 + 12345) % 2147483648
def mix(r: int, n: int) -> int:
    x = r ^ (r >> 7)
    return x % n
def look(xs: list[int], i: int) -> int: return xs[i]
def find(p: list[int], x: int) -> int:
    while p[x] != x:
        p[x] = p[p[x]]
        x = p[x]
    return x
def probe(keys: list[int], k: int) -> int:
    i = k % len(keys)
    n = 0
    while keys[i] != 0 and keys[i] != k and n < len(keys):
        i = (i + 1) % len(keys)
        n += 1
    return i
class Store:
    def __init__(self):
        self.data: dict[int, Node] = {}
        self.order: list[int] = []
    def put(self, k: int, n: Node):
        self.data[k] = n
        self.order.append(k)
    def val(self, k: int) -> int:
        n = self.data.get(k)
        if n is None: return -1
        return n.val
'''
class G:
    def __init__(self, seed): self.r = random.Random(seed); self.ind = 1; self.out = []; self.n = 0; self.loop = 0
    def w(self, s): self.out.append("    " * self.ind + s)
    def c(self, *v): return self.r.choice(v)
    def name(self): self.n += 1; return f"z{self.n}"
    # an int expression from the names at hand
    def num(self, d=0):
        r = self.r
        k = r.randrange(21 if d < 3 else 4)
        if k < 4: return self.c(*self.ints)
        if k == 4: return str(r.randrange(-3, 40))
        if k == 5: return f"({self.num(d+1)} {self.c('+', '-')} {r.randrange(1, 9)})"
        if k == 6: return f"({self.num(d+1)} {self.c('%', '//')} {self.c('n', '7', '13')})"
        if k == 7: return f"a[{self.num(d+1)}]" if r.random() < .08 else f"a[{self.num(d+1)} % (len(a) or 1)]" if r.random() < .5 else f"(a[{self.num(d+1)} % len(a)] if a else 3)"
        if k == 8: return f"b[{self.num(d+1)} % n]"
        if k == 9: return f"d.get({self.num(d+1)}, {r.randrange(5)})"
        if k == 10: return f"len(adj[{self.num(d+1)} % n])"
        if k == 11: return f"nodes[{self.num(d+1)} % n].{self.c('val', 'get()', 'deep()')}"
        if k == 12: return f"look(b, {self.num(d+1)} % n)"
        if k == 13: return f"st.val({self.num(d+1)})"
        if k == 15: return f"pts[{self.num(d+1)} % n].{self.c('x', 'twice()')}"
        if k == 16: return f"len(pts[{self.num(d+1)} % n].s)"
        if k == 17: return f"counts.get(texts[{self.num(d+1)} % n], 1)"
        if k == 18: return f"mixed.get((texts[{self.num(d+1)} % n], {self.num(d+1)} % 3), 2)"
        if k == 19: return f"od.get({self.num(d+1)} % 30, 4)"
        if k == 14: return f"min({self.num(d+1)}, {self.num(d+1)})"
        return f"(({self.num(d+1)} * 31 + {self.num(d+1)}) & 63)"
    def cond(self):
        k = self.r.randrange(11); x = self.num(1)
        return [f"{x} in d", f"{x} not in s", f"{x} < {self.num(1)}", f"nodes[{x} % n].next is not None", f"{x} % 3 == 0", f"str({x}) in names", f"({x}, {self.num(2)} % 5) in pairs", f"{x} in st.data", f"texts[{x} % n] in counts", f"opt[{x} % n] is not None", f"{x} in od"][k]
    def block(self, depth):
        self.ind += 1; k = len(self.ints)
        for _ in range(self.r.randrange(1, 4)): self.stmt(depth)
        del self.ints[k:]; self.ind -= 1
    def stmt(self, depth):
        r = self.r; k = r.randrange(43)
        if k < 4: self.w(f"t = (t * 3 + {self.num()}) % 1000003")
        elif k == 4: self.w(f"b[{self.num()} % n] = {self.num()} % 1000")
        elif k == 5: self.w(f"d[{self.num()} % 50] = d.get({self.num()} % 50, 0) + 1")
        elif k == 6: self.w(f"s.{self.c('add', 'discard')}({self.num()} % 60)")
        elif k == 7: self.w(f"adj[{self.num()} % n].append({self.num()} % n)")
        elif k == 8: self.w(f"names[str({self.num()} % 40)] = names.get(str({self.num()} % 40), 0) + 1")
        elif k == 9: self.w(f"pairs[({self.num()} % 9, {self.num()} % 5)] = t")
        elif k == 10: self.w(f"nodes[{self.num()} % n].next = {self.c('None', 'nodes[' + self.num() + ' % n]')}")
        elif k == 11: self.w(f"nodes[{self.num()} % n].val = {self.num()} % 1000")
        elif k == 12: self.w(f"d.pop({self.num()} % 50, None)")
        elif k == 13 and self.loop: self.w(self.c(*["if %s: %s" % (self.cond(), x) for x in ("break", "continue", "continue")]))
        elif k == 14 and len(a_ := [1]) and self.loop: self.w(f"if len(a) < 90: a.append({self.num()} % 70 - 5)")
        elif k == 15 and self.loop: self.w(f"if len(a) > 3 and {self.cond()}: {self.c('a.pop()', 'a.pop(0)', 'del a[len(a) // 2]', 'a.clear()', 'a.reverse()', 'a.sort()')}")
        elif k == 16: self.w(f"st.put({self.num()} % 40, nodes[{self.num()} % n])")
        elif k == 17: self.w(f"r = step(r)"); 
        elif k == 18: self.w(f"t = (t + b[mix(r, n)]) % 1000003")
        elif k == 19:
            v = self.name(); self.w(f"{v} = {self.num()}"); self.ints.append(v)
        elif k == 20: self.w(f"adj[{self.num()} % n] = [{self.num()} % n, {self.num()} % n]")
        elif k == 21: self.w(f"nodes[{self.num()} % n] = {self.c('Node(t % 50, str(t % 9))', 'Box(t % 50, str(t % 9), 3)')}")
        elif k == 22 and depth < 3:
            self.w("try:"); self.block(depth + 1); self.w(f"except ({self.c('IndexError', 'IndexError, KeyError', 'IndexError, KeyError, ZeroDivisionError')}):"); self.w("    t += 1")
        elif k in (23, 24) and depth < 3:
            self.w(f"if {self.cond()}:"); self.block(depth + 1)
            if r.random() < .5: self.w("else:"); self.block(depth + 1)
        elif k == 25: self.w(f"nodes[{self.num()} % n].kids.append(nodes[{self.num()} % n])")
        elif k == 26: self.w(f"nodes[{self.num()} % n].table[{self.num()} % 9] = t")
        elif k == 27: self.w(f"t = (t + sum(b[q % n] for q in adj[{self.num()} % n]) + len([1 for q in a if q in d])) % 1000003")
        elif k == 28: self.w(f"groups[{self.num()} % 20].append(t % 77)")
        elif k == 29: self.w(f"t = (t + find(up, {self.num()} % n) + probe(open_, {self.num()} % 90)) % 1000003")
        elif k == 30: self.w(f"up[find(up, {self.num()} % n)] = find(up, {self.num()} % n)")
        elif k == 31: self.w(f"pts[{self.num()} % n] = Pt({self.num()} % 100, 'w' * ({self.num()} % 20))")
        elif k == 32: self.w(f"opt[{self.num()} % n] = {self.c('None', 'pts[' + self.num() + ' % n]', 'Pt(' + self.num() + ' % 9, str(t))')}")
        elif k == 33: v = self.name(); self.w(f"{v} = opt[{self.num()} % n]"); self.w(f"if {v} is not None: t = (t + {v}.x + len({v}.s)) % 1000003")
        elif k == 34: v = self.name(); self.w(f"{v} = texts[{self.num()} % n]"); self.w(f"counts[{v}] = counts.get({v}, 0) + 1")
        elif k == 35: self.w(f"texts[{self.num()} % n] = 'q' * ({self.num()} % 25) + str({self.num()} % 4)")
        elif k == 36: self.w(f"mixed[(texts[{self.num()} % n], {self.num()} % 3)] = t % 91")
        elif k == 37: v = self.name(); self.w(f"{v} = {self.num()} % 30"); self.w(f"if {v} in od: od.move_to_end({v})"); self.w(f"else: od[{v}] = t % 100"); self.w("if len(od) > 12: t += od.popitem(last=False)[1]")
        elif k > 37 and depth < 3: self.do_loop(depth)
        else: self.w(f"t = (t + {self.num()}) % 1000003")
    def do_loop(self, depth):
        r = self.r; k = r.randrange(21); v, u = self.name(), self.name(); old = len(self.ints); self.loop += 1; more = []; budget = self.name()
        self.w(f"{budget} = 0")
        heads = [(f"for {v} in a:", [v]), (f"for {v} in range(len(a)):", [v]), (f"for {v}, {u} in enumerate(a):", [v, u]), (f"for {v}, {u} in zip(a, b):", [v, u]),
                 (f"for {v} in reversed(a):", [v]), (f"for {v} in adj[{self.num(2)} % n]:", [v]), (f"for {v} in sorted(d):", [v]), (f"for {v}, {u} in list(d.items()):", [v, u]),
                 (f"for {v} in nodes:", []), (f"for {v} in range({r.randrange(3)}, n, {r.randrange(1, 4)}):", [v]), (f"for {v} in range(n - 1, -1, -1):", [v]),
                 (f"for {v}, {u} in edges:", [v, u]), (f"for {v} in sorted(s):", [v]), (f"for {v} in d:", [v]), ("", []), ("", []), ("", []),
                 (f"for {v} in pts:", []), (f"for {v} in texts:", []), (f"for {v} in opt:", []), (f"for {v} in a[{r.randrange(4)}:len(a) - {r.randrange(3)}]:", [v])]
        h, names = heads[k]
        if h:
            self.w(h); self.ints += names
            pre = [f"{budget} += 1", f"if {budget} > 60: break"]
            if k == 8: more = [f"t = (t + {v}.val + len({v}.name)) % 1000003", f"if {v}.next is not None: t += {v}.next.val", f"for {u} in {v}.kids: t += {u}.val"]
            if k == 17: more = [f"t = (t + {v}.x + len({v}.s) + b[{v}.x % n]) % 1000003"]
            if k == 18: more = [f"t = (t + counts.get({v}, 3) + len({v})) % 1000003", f"if {v} not in counts: counts[{v}] = t % 7"]
            if k == 19: more = [f"if {v} is not None: t = (t + b[{v}.x % n]) % 1000003"]
            if k == 13: more = [f"t = (t + d[{v}]) % 1000003"]
        elif k == 14:
            self.w(f"{v} = 0"); self.w(f"while {v} < len(a) and {budget} < 60:"); self.ints.append(u)
            pre = [f"{budget} += 1", f"{u} = a[{v}]", f"{v} += 1"]
        elif k == 15:
            self.w(f"queue = deque([{self.num(2)} % n])"); self.w(f"while queue and {budget} < 60:"); self.ints.append(v)
            pre = [f"{budget} += 1", f"{v} = queue.popleft()", f"for {u} in adj[{v}]:", f"    if {u} not in seen:", f"        seen.add({u})", f"        queue.append({u})", f"        t = (t + b[{u}]) % 1000003"]
        else:
            self.w(f"work = [{self.num(2)} % n]"); self.w(f"for {v} in work:"); self.ints.append(v)
            pre = [f"{budget} += 1", f"if {budget} > 60: break", f"for {u} in adj[{v}]:", f"    if b[{u}] % 7 != 3:", f"        b[{u}] = 3", f"        work.append({u})"]
        self.ind += 1
        for p in pre + more: self.w(p)
        if k == 13:   # the table must not change
            self.w(f"t = (t + {self.num()}) % 1000003")
            self.w(f"if {self.cond()}: t += 1")
        self.ind -= 1
        if k != 13: self.block(depth + 1)
        self.loop -= 1; del self.ints[old:]
    def program(self, count):
        self.out = [HEAD]; self.ind = 0
        for f in range(count):
            self.ind = 0; self.ints = ["t", "r"]; self.loop = 0
            self.w(f"def f{f}(seed: int) -> int:"); self.ind = 1; r = self.r; n = r.choice([1, 3, 8, 20, 50])
            for l in f'''n = {n}
r = seed
a: list[int] = [(i * 7 + seed) % {r.choice([n, n, n, n + 4])} - {r.choice([0, 0, 0, 2])} for i in range({r.choice([0, 5, 30, 60])})]
b: list[int] = [(i * i + 3) % 97 for i in range(n)]
adj: list[list[int]] = [[(i * 3 + j * 5) % n for j in range(i % 5)] for i in range(n)]
edges: list[tuple[int, int]] = [((i * 5 + 1) % n, (i * 11 + 2) % n) for i in range(30)]
d: dict[int, int] = {{i: i * 2 for i in range({r.choice([0, 4, 30])})}}
s: set[int] = {{i * 3 for i in range(9)}}
seen: set[int] = set()
names: dict[str, int] = {{str(i): i for i in range(9)}}
pairs: dict[tuple[int, int], int] = {{(i, i % 5): i for i in range(6)}}
nodes: list[Node] = [Node(i, "n" + str(i)) if i % 3 else Box(i, "b", i) for i in range(n)]
for i in range(n - 1): nodes[i].next = nodes[(i * 5 + 2) % n]
st = Store()
for i in range(0, n, 2): st.put(i, nodes[i])
groups = defaultdict(list)
groups[0].append(0)
up: list[int] = list(range(n))
open_: list[int] = [0] * 16
pts: list[Pt] = [Pt(i * 3 % 50, "p" * (i * 7 % 22)) for i in range(n)]
opt: list[Pt | None] = [None if i % 3 == 0 else pts[(i * 5) % n] for i in range(n)]
texts: list[str] = ["t" * (i * 5 % 26) + str(i % 7) for i in range(n)]
counts: dict[str, int] = {{}}
mixed: dict[tuple[str, int], int] = {{}}
od: OrderedDict[int, int] = OrderedDict()
t = 0'''.split("\n"): self.w(l)
            for _ in range(r.randrange(2, 5)): self.do_loop(0)
            for _ in range(r.randrange(3)): self.stmt(1)
            self.w("return (t + sum(b) + len(a) + sum(len(x) for x in adj) + sum(d.values()) + len(s) + sum(names.values()) + len(st.order) + sum(x.val for x in nodes) + len(groups) + sum(up) + sum(p.x + len(p.s) for p in pts) + sum(counts.values()) + len(mixed) + sum(od.values()) + sum(len(x) for x in texts)) % 1000003")
        self.ind = 0
        self.w("def main():"); self.ind = 1
        for f in range(count):
            self.w(f"for seed in ({f + 1}, {f * 3 + 17}):")
            self.w("    try: print(%d, f%d(seed))" % (f, f)); self.w("    except (IndexError, KeyError, ZeroDivisionError, RuntimeError) as e: print(%d, type(e).__name__)" % f)
        self.ind = 0; self.w("main()"); return "\n".join(self.out) + "\n"

def one(seed):
    d = Path(DIR, str(seed)); d.mkdir(); p = d / "p.cyp"; p.write_text(G(seed).program(4), encoding="utf-8"); env = dict(os.environ, NO_COLOR="1", PYTHONUTF8="1", CYPRA_AHEAD="off" if OFF else "always")
    want = subprocess.run([sys.executable, "-c", "import sys; exec(compile(open(sys.argv[1], encoding='utf-8').read(), sys.argv[1], 'exec'))", "p.cyp"], capture_output=True, text=True, encoding="utf-8", cwd=d, env=env)
    if want.returncode: return seed, "CPython: " + want.stderr[-300:]
    b = subprocess.run([CYPRA, "build", "p.cyp", "-o", "p.exe"], capture_output=True, text=True, encoding="utf-8", cwd=d, env=env)
    if b.returncode: return seed, "does not compile: " + b.stderr[:600]
    for stress in "", "4096":
        try: got = subprocess.run([str(d / "p.exe")], capture_output=True, text=True, encoding="utf-8", cwd=d, env=dict(env, CY_GC_STRESS=stress) if stress else env, timeout=300)
        except subprocess.TimeoutExpired: return seed, "runs for more than five minutes"
        if got.returncode or got.stdout != want.stdout:
            w, g = want.stdout.split("\n"), got.stdout.split("\n"); k = next((i for i in range(min(len(w), len(g))) if w[i] != g[i]), min(len(w), len(g)))
            return seed, f"exit {got.returncode}{', collector under stress' if stress else ''}, line {k + 1}: CPython {w[k:k+1]}, Cypra {g[k:k+1]} {got.stderr[-200:]}"
    if not KEEP:
        for f in d.iterdir(): f.unlink()
    return seed, None

if __name__ == "__main__":
    a = sys.argv[1:]; OFF, KEEP, jobs = "off" in a, "-k" in a, 3
    if "-j" in a: i = a.index("-j"); jobs = int(a[i + 1]); del a[i:i + 2]
    a = [x for x in a if x not in ("off", "-k")]
    if len(a) != 3: sys.exit(__doc__)
    CYPRA = str(Path(a[0]).resolve()); DIR = tempfile.mkdtemp(prefix="random_ahead"); first, end = int(a[1]), int(a[2]); bad = 0
    with cf.ThreadPoolExecutor(jobs) as ex:
        for s, e in ex.map(one, range(first, end)):
            if e: bad += 1; print(f"seed {s}: {e}\n  {DIR}/{s}/p.cyp", flush=True)
    print(f"{end - first} programs, {bad} differ"); sys.exit(bad > 0)
