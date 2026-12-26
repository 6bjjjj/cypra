"""random_errors.py FIRST COUNT -b CYPRA -d STD [-j N] [-k]     every way to an exception of the language, compared with CPython: its type, str(e), repr(e)
The same operation in all the forms in which the compiler may know more or less about it: with constants, with a global that never changes, with a parameter, an element, a field;
in a function, a method, a lambda, a loop, a comprehension, a generator, a closure, at the top; its value used, stored, or thrown away; caught as the class itself, as Exception or as a base.
Rule that it proves: whatever the compiler knows, an exception is raised where Python raises it, and the program sees Python's text."""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor

# operation: what stands for {a}, {b} ... are ints (bad value first, then a good one)
OPS = [
    ("[4, 5, 6][{0}]", [(7, 1), (-4, -1)]), ("'abc'[{0}]", [(3, 0), (-9, -3)]), ("b'abc'[{0}]", [(3, 0)]), ("tuple([4, 5, 6][:{1}])[{0}]", [(5, 1), (3, 3)]),
    ("[4, 5].pop({0})", [(2, 0), (-3, 1)]), ("[4][:{0}].pop()", [(0, 1)]), ("7 // {0}", [(0, 2)]), ("7 % {0}", [(0, 2)]), ("7 / {0}", [(0, 2)]), ("7.5 / {0}", [(0, 2)]), ("7.5 // {0}", [(0, 2)]), ("7.5 % {0}", [(0, 2)]),
    ("divmod(7, {0})", [(0, 2)]), ("divmod(7.5, {0})", [(0, 2)]), ("pow(2, 5, {0})", [(0, 7)]), ("pow(2, {0}, 4)", [(-1, 3)]), ("0.0 ** {0}", [(-1, 2)]), ("math.sqrt({0})", [(-1, 4)]),
    ("[4, 5].index({0})", [(9, 4)]), ("(4, 5).index({0})", [(9, 4)]), ("['a', 'b'].index(str({0}))", [(9, 0)]), ("'abc'.index(chr(97 + {0}))", [(9, 1)]), ("{{1: 2, 3: 4}}[{0}]", [(5, 1)]), ("{{'k1': 2}}['k' + str({0})]", [(5, 1)]), ("{{1: 2, 3: 4}}.pop({0})", [(5, 3)]),
    ("{{(1, 2): 5}}[({0}, 2)]", [(4, 1)]), ("chr({0})", [(-1, 65), (1114112, 66)]), ("1 << {0}", [(-1, 3)]), ("64 >> {0}", [(-2, 3)]), ("list(range(1, 9, {0}))", [(0, 3)]), ("len(range(1, 9, {0}))", [(0, 3)]), ("[4, 5, 6][::{0}]", [(0, 2)]), ("'abc'[::{0}]", [(0, -1)]),
    ("int('1' * {1} + 'x' * {0})", [(1, 2), (2, 1)]), ("int('z', 30 + {0})", [(4, 6), (9, 6)]), ("float('1.' + 'x' * {0})", [(1, 1)]), ("math.log({0})", [(0, 1), (-1, 2)]), ("math.exp({0})", [(1000, 1)]), ("math.acos({0})", [(2, 1)]), ("math.factorial({0})", [(-1, 4)]),
    ("math.isqrt({0})", [(-1, 9)]), ("min([4, 5][:{0}])", [(0, 1)]), ("max([4, 5][:{0}], key=abs)", [(0, 1)]), ("next(iter([4, 5][:{0}]))", [(0, 1)]), ("'a b'.split(' ' * {0})", [(0, 1)]), ("'ab'.center(9, 'x' * {0})", [(2, 1), (0, 1)]), ("ord('a' * {0})", [(2, 1), (0, 1)]),
    ("bytes([1, {0}])", [(256, 7), (-1, 8)]), ("bytes(bytearray([1, {0}]))", [(256, 7), (-1, 8)]), ("list(itertools.islice([1, 2, 3], {0}))", [(-1, 2)]), ("random.choice([5, 5][:{0}])", [(0, 1)]), ("sum([1, 2]) // ({0} - {0})", [(1, 1)]), ("heapq.heappop([4, 5][:{0}])", [(0, 1)]),
    ("collections.deque([4, 5][:{0}]).popleft()", [(0, 1)]), ("(lambda p: p[0] + p[1])([4, 5][:{0}])", [(1, 2)]), ("un2([4, 5, 6][:{0}])", [(1, 2), (3, 2)]), ("un2s([4, 5, 6][:{0}])", [(1, 2), (0, 3)]), ("setitem([4, 5], {0})", [(2, 1), (-3, -1)]), ("delitem([4, 5], {0})", [(2, 1), (-3, -1)]),
    ("check({0})", [(3, 5)]), ("int(math.inf * {0})", [(1, 1)]), ("int(math.nan * {0})", [(1, 1)]), ("round(math.inf * {0})", [(1, 1)]),
]
HEAD = '''import math, itertools, random, heapq, collections
def un2(v):
    a, b = v
    return a + b
def un2s(v):
    a, b, *c = v
    return a + b
def setitem(v, i):
    v[i] = 9
    return v
def delitem(v, i):
    del v[i]
    return v
def check(x):
    assert x > 4
    return x
class Box:
    def __init__(self, x: int) -> None: self.x = x
def told(e: BaseException) -> str: return f"{type(e).__name__} | {e} | {e!r}"
'''
class G:
    def __init__(self, seed): self.r = random.Random(seed); self.n = 0; self.top = []; self.out = []
    def value(self, v, how): # an expression for the int v that the compiler knows more or less about, and what has to stand in front (at the top)
        self.n += 1; n = f"v{self.n}"
        if how == "literal": return str(v) if v >= 0 else f"({v})"
        if how == "global": self.top.append(f"{n} = {v}"); return n
        if how == "changed": self.top += [f"{n} = {v}", f"def set_{n}() -> None:\n    global {n}\n    {n} += 0", f"set_{n}()"]; return n
        if how == "element": self.top.append(f"{n} = [{v}, 1]"); return f"{n}[0]"
        if how == "field": self.top.append(f"{n} = Box({v})"); return f"{n}.x"
        if how == "sum": self.top.append(f"{n} = [{v} - 3, 1]"); return f"({n}[0] + 3)"
        return n
    def one(self, k):
        r = self.r; op, vals = r.choice(OPS); bad = r.random() < 0.75; v = r.choice(vals); v = v if bad else (v[1], v[0] if v[0] > 0 else 1)
        hows = [r.choice(["literal", "global", "changed", "element", "field", "sum", "param"]) for _ in range(2)]; names = []; args = []
        for x, how in zip(v, hows):
            if how == "param": self.n += 1; names.append(f"p{self.n}"); args.append(str(x))
            else: names.append(self.value(x, how)); args.append(None)
        if "range(1, 9" in op and names[0] == "0": names[0] = "0 * 1" # (the compiler refuses a step of 0 that is written there)
        e = op.format(*names); ps = ", ".join(f"{n}: int" for n, a in zip(names, args) if a is not None and n in e); call = ", ".join(a for n, a in zip(names, args) if a is not None and n in e)
        place = r.choice(["def", "def", "method", "lambda", "loop", "comp", "gen", "closure", "nested"]); place = "def" if "next(" in op and place == "gen" else place # (RuntimeError: repaired in another tree, tests/random/check.py)
        use = r.choice(["show", "show", "store", "drop"]); f = f"f{k}"
        stmt = {"show": f"return str({e})", "store": f"x = {e}", "drop": e}[use]; tail = "" if use == "show" else "\n    return 'nothing raised'"; go = f"{f}({call})"
        if place == "lambda" or place == "comp":
            body = f"str({e})" if place == "lambda" else f"str([{e} for _ in range(2)])"
            self.top.append(f"def {f}({ps}) -> str: return (lambda: {body})()" if place == "lambda" else f"def {f}({ps}) -> str: return {body}")
        elif place == "loop": self.top.append(f"def {f}({ps}) -> str:\n    s = ''\n    for i in range(3):\n        s += str({e})\n    return s")
        elif place == "gen": self.top.append(f"def g{k}({ps}):\n    yield 1\n    {'y = ' if use == 'store' else ''}{e}\n    yield 2\ndef {f}({ps}) -> str: return str(list(g{k}({', '.join(n for n, a in zip(names, args) if a is not None and n in e)})))")
        elif place == "closure": self.top.append(f"def {f}({ps}) -> str:\n    def inner() -> str:\n        {stmt}{tail.replace(chr(10), chr(10) + '    ')}\n    return inner()")
        elif place == "method": self.top.append(f"class C{k}:\n    def go(self{', ' if ps else ''}{ps}) -> str:\n        {stmt}{tail.replace(chr(10), chr(10) + '    ')}"); go = f"C{k}().go({call})"
        elif place == "nested": self.top.append(f"def {f}({ps}) -> str:\n    try:\n        {stmt}\n    finally: print('finally')" + tail)
        else: self.top.append(f"def {f}({ps}) -> str:\n    {stmt}{tail}")
        c = r.choice(["Exception", "Exception", "BaseException", "(ValueError, ArithmeticError, LookupError, TypeError, AssertionError, StopIteration)"])
        self.top.append(f"try: print({k}, {go})\nexcept {c} as e: print({k}, told(e))" if r.random() < 0.7 else f"def m{k}() -> None:\n    try: print({k}, {go})\n    except {c} as e: print({k}, repr(e), str(e))\nm{k}()")
    def program(self):
        for k in range(12): self.one(k)
        return HEAD + "\n".join(self.top) + "\n"
def main():
    a = sys.argv[1:]
    def opt(n, d=None):
        if n in a: i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return v
        return d
    b, std, jobs = os.path.abspath(opt("-b")), opt("-d"), int(opt("-j", "3")); keep = "-k" in a; first, count = int(a[0]), int(a[1]); env = {**os.environ, "NO_COLOR": "1"}
    if std: env["CYPRA_STD"] = os.path.abspath(std)
    d = tempfile.mkdtemp(dir="."); bad = {"differ": 0, "refused": 0}
    def run(seed):
        f = os.path.join(d, f"e{seed}.cyp"); open(f, "w", encoding="utf-8").write(G(seed).program()); p = subprocess.run([sys.executable, f], capture_output=True, text=True, encoding="utf-8")
        q = subprocess.run([b, "run", f], capture_output=True, text=True, encoding="utf-8", env=env); return seed, p, q, f
    with ThreadPoolExecutor(jobs) as ex:
        for seed, p, q, f in ex.map(run, range(first, first + count)):
            if p.returncode: print(seed, "GENERATOR:", p.stderr.strip().split("\n")[-1]); continue
            if p.stdout != q.stdout:
                x, y = p.stdout.split("\n"), q.stdout.split("\n"); err = ": error: " in q.stdout + q.stderr and "@program" not in q.stdout + q.stderr; bad["refused" if err else "differ"] += 1
                if err: print(seed, "REFUSED", next(l for l in (q.stdout + q.stderr).split("\n") if ": error: " in l)[-200:])
                else: k = next((i for i in range(max(len(x), len(y))) if (x + [""] * 99)[i] != (y + [""] * 99)[i]), 0); print(seed, "DIFFERS line", k + 1, "\n   want", (x + [""] * 99)[k][:200], "\n   got ", (y + [""] * 99)[k][:200], q.stderr[-200:])
            elif not keep: os.unlink(f)
    print(count, "programs:", bad)
if __name__ == "__main__": main()
