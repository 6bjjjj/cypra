"""Random programs around boards: loops over small constant tables, places next to a variable, rays that end at the first number that is not 0, elements that are read again
after something may have changed them, functions with constant arguments, and functions that make a list and let others fill it. Indices leave the lists on purpose, at both ends.
Every program is run by CPython and by the compiler; a single difference is an error (cgen/few.rs, special.rs, makers.rs).

usage: python tests/tools/random_boards.py COMPILER FIRST_SEED END_SEED [FUNCTIONS] [--native] [--off]        needs CYPRA_STD; stops at the first difference and keeps that program"""
import os, random, subprocess, sys, tempfile

HEAD = '''
WHITE = 8
BLACK = 16
STEPS = (1, -1, 7, -7)
class Tables:
    def __init__(self) -> None:
        self.straight: list[int] = [1, -1, 8, -8]
        self.diagonal: list[int] = [9, 7, -7, -9]
        self.around: list[int] = self.straight + self.diagonal
        self.far: list[int] = [17, 15, -15, -17, 10, -10]
        self.ways: list[list[int]] = [[], self.straight, self.diagonal, self.around, [], self.far]
        self.worth: list[int] = [0] * 64
        for i in range(64): self.worth[i] = i * 37 % 23 - 9
class Board:
    def __init__(self, seed: int, size: int) -> None:
        self.tables = Tables()
        self.cells: list[int] = [0] * 64
        self.marks: list[int] = [0] * 64
        self.free: list[int] = []
        self.count = 0
        self.at = 5
        self.seed = seed
        self.where: list[int] = [i * 5 % 64 for i in range(16)]
        for i in range(64):
            seed = seed * 48271 % 2147483647
            self.cells[i] = seed % 11 * 3 if seed % 5 < 2 else 0
        for i in range(size):
            seed = seed * 48271 % 2147483647
            self.free.append(seed % 7 if seed % 3 == 0 else 0)
    def poke(self, i: int, v: int) -> int:
        self.cells[i % 64] = v
        self.count += 1
        return v
    def grow(self, v: int) -> int:
        if len(self.free) < 90: self.free.append(v)
        return len(self.free)
    def cut(self) -> int:
        if len(self.free) > 12: self.free.pop()
        return len(self.free)
def quiet(x: int) -> int: return x * 3 % 101
'''

def program(seed, functions=40):
    r = random.Random(seed); out = [HEAD]; made = []
    for f in range(functions):
        inline = "@inline\n" if r.random() < .3 else ""; us = r.random() < .7; keeps = r.random() < .5
        L = [f"{inline}def f{f}(b: Board, a: int, s: int, side: int, flag: bool, out: list[int]) -> int:"]
        L += ["    tables = b.tables", "    cells = b.cells", "    marks = b.marks", "    free = b.free", "    t, u, total, up = s, a, 0, 1 if side == WHITE else -1", "    other = side ^ 24"]
        LISTS = ["cells", "cells", "cells", "marks", "free", "free", "b.cells", "b.free", "tables.worth", "out"]
        def place():
            v = r.choice(["s", "s", "t", "u", "a", "x", "b.at", "b.where[a % 16]"]); k = r.random()
            return v if k < .35 else f"{v} + {r.choice(['up', str(r.randrange(1, 20)), 'd', 'd', 'd + up'])}" if k < .8 else f"{v} - {r.choice(['up', str(r.randrange(1, 20)), 'd'])}"
        def read(): return f"{r.choice(LISTS)}[{place()}]"
        def cond():
            k = r.random()
            if k < .45: return f"{read()} {r.choice(['==', '!=', '>', '<='])} {r.choice(['0', '3', 'total % 7', read()])}"
            if k < .6: return r.choice(["side == WHITE", "flag", "not flag", "side != BLACK", "other == WHITE"])
            if k < .75: return f"{cond()} {r.choice(['and', 'or'])} {cond()}"
            return f"{r.choice(['t', 'u', 'x', 's'])} {r.choice(['<', '>', '=='])} {r.choice(['a', '20', '50', 'total % 40'])}"
        def value():
            k = r.random()
            return read() if k < .5 else f"{read()} + {read()}" if k < .7 else r.choice(["total % 13", "d", "x", "side", f"quiet({r.choice('stu')})", f"b.poke({place()}, {r.randrange(5)})", "b.grow(d)", "b.cut()", "len(out)", f"max({read()}, x)", f"({read()} if {cond()} else {read()})"])
        def block(ind, depth, loop):
            p = "    " * ind; B = []
            for _ in range(r.randrange(1, 4)):
                k = r.random()
                if k < .22: B.append(f"{p}total = (total * 7 + {value()}) % 1000003")
                elif k < .34: B.append(f"{p}{r.choice('tux')} = {r.choice([place(), value(), read()])}")
                elif k < .42: B.append(f"{p}{r.choice(['cells', 'marks', 'free', 'b.cells', 'b.free'])}[{place()}] = {r.choice(['0', '5', value()])}")
                elif k < .47: B.append(f"{p}if len(out) < 60: out.append({value()})")
                elif k < .50: B.append(f"{p}{r.choice(['marks', 'cells'])}[{place()}] += {r.randrange(1, 4)}")
                elif k < .54: B.append(p + r.choice([f"b.at = {place()}", f"b.at = b.at * 2 + {r.randrange(3)} & 63", f"b.where[{r.choice(['a', 's'])} % 16] = {value()}", f"b.where[{r.choice(['a', 's'])} % 16] = {place()} & 63", "b.at ^= 24", "b.at -= 1"]))
                elif k < .66 or depth == 0:
                    if depth == 0: B.append(f"{p}total += {read()}"); continue
                    B.append(f"{p}if {cond()}:"); B += block(ind + 1, depth - 1, loop)
                    if r.random() < .4: B.append(f"{p}else:"); B += block(ind + 1, depth - 1, loop)
                elif k < .76:
                    v, l = r.choice("tu"), r.choice(["cells", "marks", "free", "b.cells"]); B.append(f"{p}{v} = {r.choice(['s', 'a', 't'])} + {r.choice(['d', '1', 'up'])}")
                    w = r.random()
                    if w < .5: B.append(f"{p}while {l}[{v}] == 0: {v} += {r.choice(['d if d else 1', 'up', '1', '-1'])}")
                    else: B += [f"{p}while {l}[{v}] == 0{r.choice(['', '', ' and total < 900000', ' and ' + read() + ' != 5'])}:", f"{p}    total += {r.choice(['1', 'x', read()])}", f"{p}    {v} += {r.choice(['up', '1', '-1', 'd or 1'])}"]
                    B.append(f"{p}total += {l}[{v}] * 5 + {v}")
                elif loop < 2:
                    src = r.choice(["tables.straight", "tables.diagonal", "tables.around", "tables.far", "STEPS", "(1, -1)", "[2, -2, 3]", "tables.ways[a % 4]", "tables.ways[5]", "range(up - 1, up + 2, 2)"])
                    B.append(f"{p}for d in {src}:"); B += block(ind + 1, depth - 1, loop + 1)
                    if r.random() < .2: B.append(f"{p}    if {cond()}: {r.choice(['break', 'continue', 'return total + d'])}"); B.append(f"{p}    total += 1")
                else: B.append(f"{p}total += {read()} - {read()}")
            return B
        L += ["    d = 0", "    x = 0"] + block(1, 3, 0) + [f"    return total + len(out)"]; out.append("\n".join(L))
        const = [f"f{f}(b, a, s, {r.choice(['WHITE', 'BLACK', 'side'])}, {r.choice(['True', 'False', 'flag'])}, out)" for _ in range(2)]
        out.append(f"def g{f}(b: Board, a: int, s: int, side: int, flag: bool) -> list[int]:\n    out: list[int] = []\n    h{f}(b, a, s, side, flag, out)\n    return out")
        out.append(f"def h{f}(b: Board, a: int, s: int, side: int, flag: bool, out: list[int]) -> None:\n    out.append(a)\n    n = {const[0]}\n    if n % 3: n += {const[1]}\n    out.append(n)")
        deep = r.random() < .5
        out.append(f"def k{f}(b: Board, a: int, s: int, side: int, depth: int) -> int:\n    if depth == 0: return a\n    mine = g{f}(b, a, s, side, depth % 2 == 0)\n    n = len(mine)\n    for m in mine: n = (n * 5 + m) % 100003\n"
                   + (f"    n += k{f}(b, a + 1, s - 1, side ^ 24, depth - 1)\n    mine = g{f}(b, a + 2, s, side, True)\n    n += len(mine) + sum(mine) % 1009\n" if deep else "") + "    return n")
        made.append(f)
    out.append('''def show(b: Board) -> str: return f"{sum(i * x for i, x in enumerate(b.cells)) % 1000003} {sum(i * x for i, x in enumerate(b.marks)) % 1000003} {len(b.free)} {sum(b.free)} {b.count} {b.at} {sum(b.where)}"''')
    out.append('''def run(name: str, f, seed: int, a: int, s: int, side: int, size: int):
    b = Board(seed, size)
    try: print(name, f(b, a, s, side, 3), show(b))
    except IndexError: print(name, "IndexError", show(b))''')
    for f in made:
        for q in range(4): out.append(f"run('k{f}', k{f}, {r.randrange(1, 10**6)}, {r.choice([0, 5, 20, 33, 47, -3, 62])}, {r.choice([0, 1, 9, 17, 27, 36, 45, 55, 63, -1, -20, 70])}, {r.choice(['WHITE', 'BLACK'])}, {r.choice([14, 40, 64, 80])})")
    return "\n".join(out) + "\n"

if __name__ == "__main__":
    a = [x for x in sys.argv[1:] if not x.startswith("--")]
    if len(a) < 3: sys.exit(__doc__)
    more = ["--native"] if "--native" in sys.argv else []; env = dict(os.environ, **({"CYPRA_LISTS": "off"} if "--off" in sys.argv else {})); d = tempfile.mkdtemp(prefix="random_boards")
    for seed in range(int(a[1]), int(a[2])):
        p = os.path.join(d, f"r{seed}.cyp"); open(p, "w", newline="\n").write(program(seed, int(a[3]) if len(a) > 3 else 40))
        try: want = subprocess.run([sys.executable, "-c", "import sys; inline = lambda f: f; exec(compile(open(sys.argv[1]).read(), sys.argv[1], 'exec'))", p], capture_output=True, text=True, timeout=60)
        except subprocess.TimeoutExpired: print(f"seed {seed}: CPython needs too long"); continue
        got = subprocess.run([a[0], "run", *more, p], capture_output=True, text=True, stdin=subprocess.DEVNULL, env=env)
        if want.returncode: sys.exit(f"seed {seed}: CPython fails: {want.stderr[-300:]} {p}")
        if got.returncode or got.stdout != want.stdout:
            x, y = want.stdout.split("\n"), got.stdout.split("\n"); k = next((i for i, (u, v) in enumerate(zip(x, y)) if u != v), min(len(x), len(y)))
            sys.exit(f"seed {seed}: DIFFERENT, {p}\n  CPython: {x[k:k + 1]}\n  Cypra:    {y[k:k + 1]}\n{got.stderr[-900:]}")
        os.remove(p); print(f"seed {seed}: the same, {want.stdout.count(chr(10))} lines, {want.stdout.count('IndexError')} errors", flush=True)
    os.rmdir(d)
