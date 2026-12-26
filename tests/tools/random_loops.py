"""Random programs with loops in loops: divisors that stay or change, parts of lists that stay or change, headers and generators that change them.
Every program is run by CPython and by Cypra; a single difference is an error of the compiler (cgen/steady.rs, nest.rs, ranges.rs).

usage: python tests/tools/random_loops.py CYPRA FIRST_SEED END_SEED [FUNCTIONS] [--native]        needs CYPRA_STD; stops at the first difference and keeps that program"""
import os, subprocess, tempfile
import random, sys
def program(seed, functions=60):
    r = random.Random(seed); out = ['class Box:\n    def __init__(self, n: int, items: list[int]):\n        self.n = n\n        self.items = items\n    def bump(self, k: int) -> int:\n        self.n = (self.n + k) % 17\n        self.items.append(k % 9)\n        return self.n % 4\n    def ticks(self, k: int):\n        for i in range(k):\n            yield i\n            self.n += 1\n            self.items[0] = i\ncounter = 5\ndef tick() -> int:\n    global counter\n    counter = (counter * 7 + 3) % 23\n    return counter % 3\ndef wipe(xs: list[int]) -> int:\n    xs[-1] = xs[0] + 1\n    if len(xs) < 30: xs.append(4)\n    return 2\n']
    for f in range(functions):
        V = ["a", "b", "c", "d", "e"]
        def atom(): return r.choice(V + V + ["box.n", "counter", "len(xs)", "len(box.items)", "xs[0]", str(r.randrange(-9, 60))])
        def expr(k=2):
            if k == 0 or r.random() < .3: return atom()
            o = r.choice(["+", "-", "%", "//", "%", "//", "*"]); x, y = expr(k - 1), atom()
            if o in "%//": return f"({x} {o} ({y}) if ({y}) != 0 else {atom()})" if r.random() < .6 else f"({x} {o} {r.choice(V)}_)"
            return f"({x} {o} {y})"
        def guard(e):          # `v_` stands for a divisor variable that is never 0
            for v in V: e = e.replace(v + "_)", f"{v} if {v} else 1)") if False else e.replace(f"{v}_)", f"({v} | 1))")
            return e
        def ex(k=2): return guard(expr(k))
        def part():
            lo, hi = r.choice(["", "1", "-2", "a % 5", "0"]), r.choice(["", "3", "-1", "b % 6", "4"])
            return f"{r.choice(['xs', 'ys', 'box.items'])}[{lo}:{hi}]"
        def block(depth, ind, loops):
            p = "    " * ind; L = []
            for _ in range(r.randrange(1, 4)):
                w = r.random(); v = r.choice(V)
                if w < .38 or depth == 0: L.append(f"{p}{v} = {ex()} % 1009")
                elif w < .45: L.append(f"{p}total = (total * 3 + {ex()}) % 1000003")
                elif w < .50: L.append(f"{p}{r.choice(['xs', 'ys', 'box.items'])}[{r.choice(['0', '-1', 'a % 2'])}] = {ex(1)} % 50")
                elif w < .53: L.append(f"{p}if len(xs) < 20: {r.choice(['xs', 'ys'])}.append({v} % 9)")
                elif w < .58: L.append(f"{p}{v} = {r.choice(['box.bump(' + v + ')', 'tick()', 'wipe(xs)', 'wipe(ys)'])}")
                elif w < .63: L.append(f"{p}if {atom()} > {atom()}:"); L += block(depth - 1, ind + 1, loops)
                elif loops < 3:
                    t = r.random(); i = r.choice(V)
                    if t < .3: L.append(f"{p}for {i} in range({r.choice(['4', 'tick() + 2', 'box.bump(2) + 1', str(r.randrange(1, 8))])}):")
                    elif t < .55: L.append(f"{p}for {i} in {part()}:")
                    elif t < .65: L.append(f"{p}for {i}, {r.choice([x for x in V if x != i])} in zip({part()}, {part()}):")
                    elif t < .72: L.append(f"{p}for {i} in reversed({part()}):")
                    elif t < .79: L.append(f"{p}for {i} in box.ticks(3):")
                    elif t < .86: L.append(f"{p}for {i} in {r.choice(['(3, 5, 8)', 'pair', '[7, 9, 2, 30]'])}:")
                    else:
                        k = f"k{ind}_{r.randrange(1000)}"; L.append(f"{p}{k} = 0"); L.append(f"{p}while {k} < 4 and {ex(1)} != 77:"); L.append(f"{p}    {k} += 1")
                    L += block(depth - 1, ind + 1, loops + 1)
                    L.append(f"{p}    total = (total * 5 + {ex()} + {i}) % 1000003")
                    if r.random() < .15: L.append(f"{p}    if total % 7 == 3: break")
                else: L.append(f"{p}total = (total + sum({part()}) + {ex()}) % 1000003")
            return L
        out.append(f"def f{f}(a: int, b: int, xs: list[int], ys: list[int], box: Box) -> int:\n    c, d, e, total = 3, 7, 11, 1\n    pair = (a, 4, b)\n" + "\n".join(block(4, 1, 0)) + "\n    return (total * 31 + a + b * 3 + c * 5 + d * 7 + e + sum(xs) + sum(ys) + box.n + sum(box.items)) % 1000003\n")
    out.append("def run(name: str, f, a: int, b: int):\n    xs = [a, b, 5, 8, 13]\n    try: print(name, f(a, b, xs, xs if a % 2 else [1, 2, 3, 4], Box(b, xs if b % 3 == 0 else [6, 7])), xs)\n    except (ZeroDivisionError, IndexError, ValueError) as e: print(name, 'raises', xs)")
    out += [f"for a, b in [(1, 2), (12, 7), (-5, 9)]: run('f{f}', f{f}, a, b)" for f in range(functions)]
    return "\n".join(out) + "\n"
def main(program, doc):
    a = [x for x in sys.argv[1:] if x != "--native"]
    if len(a) < 3: sys.exit(doc)
    more = ["--native"] if "--native" in sys.argv else []; d = tempfile.mkdtemp(prefix="random_loops")
    for seed in range(int(a[1]), int(a[2])):
        p = os.path.join(d, f"r{seed}.cyp"); open(p, "w", newline="\n").write(program(seed, int(a[3]) if len(a) > 3 else 60))
        want = subprocess.run([sys.executable, "-c", "import sys; exec(compile(open(sys.argv[1]).read(), sys.argv[1], 'exec'))", p], capture_output=True, text=True)
        got = subprocess.run([a[0], "run", *more, p], capture_output=True, text=True, stdin=subprocess.DEVNULL)
        if want.returncode: sys.exit(f"seed {seed}: CPython fails: {want.stderr[-300:]}")
        if got.returncode or got.stdout != want.stdout:
            x, y = want.stdout.split("\n"), got.stdout.split("\n"); k = next((i for i, (u, v) in enumerate(zip(x, y)) if u != v), min(len(x), len(y)))
            sys.exit(f"seed {seed}: DIFFERENT, {p}\n  CPython: {x[k:k + 1]}\n  Cypra:    {y[k:k + 1]}\n{got.stderr[-600:]}")
        os.remove(p); print(f"seed {seed}: the same, {want.stdout.count(chr(10))} lines", flush=True)
    os.rmdir(d)
if __name__ == "__main__": main(program, __doc__)
