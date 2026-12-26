#!/usr/bin/env python3
"""The type checker ends for every program: values of unknown type that are handed on, by recursion or from function to function. Every attempt to learn
something at one level used to be repeated at every other one, 2 ** depth times (check/mod.rs, `vain`).

    python tests/tools/deep_unknown.py [CYPRA] [-n PROGRAMS] [-s SEED] [-t SECONDS] [-o OLD]

Each program has to be answered in time, with "ok" or with an error in the program. Every third one is right, its types only become known at the last level: it
has to be accepted. With -o another compiler is asked, too (its std beside it or in OLD_STD): what it accepts has to be accepted."""
import os, pathlib, random, subprocess, sys, tempfile, time
ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return type(d)(v)
N, SEED, LIMIT, OLD = take("-n", 200), take("-s", 1), take("-t", 10.0), take("-o", ""); CYPRA = os.path.abspath(A[0] if A else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
def program(r):
    depth = r.choice([2, 5, 12, 25, 40, 80]); o = "class Box:\n    def __init__(self, a=None, b=None):\n        self.a = a\n" + r.choice(["", "        self.b = b\n", "        self.c = []\n"])
    use = lambda x: r.choice([f"{x}.a", f"{x}.b", f"{x}[0]", f"{x}.what", f"len({x})", f"{x} + 1", x, f"[{x}]", f"({x}, {x})" if depth < 12 else x, f"{x}.pop()", "None", "[]", "{}"])
    kind = r.randrange(4)
    if kind == 0:       # one function calls the next
        for k in range(depth): o += f"def f{k}(x):\n" + r.choice(["", "    y = None\n", "    y = []\n", f"    y = {use('x')}\n"]) + (f"    {r.choice(['return ', 'z = ', ''])}f{k - 1}({use('x')})" + r.choice(["", f"\n    f{k - 1}({use('x')})", f"\n    return f{k - 1}({r.choice(['x', 'y'])})" if "y =" in o.rsplit("def ", 1)[1] else ""]) if k else f"    return {use('x')}") + "\n"
        o += f"q = {r.choice(['None', '[]', 'Box()', 'Box(None, Box())', '{}'])}\nf{depth - 1}(q)\n"
    elif kind == 1:     # a function calls itself, several times
        o += f"def walk(t{', n=0' if r.random() < .4 else ''}):\n    l, m = {use('t')}, {use('t')}\n    if {r.choice(['l is None', 'None', 'not l', 'm'])}: return {r.choice(['1', 'None', 'l', '[]'])}\n    return " + r.choice([" + ", " or ", ", "]).join(f"walk({r.choice(['l', 'm', use('l')])})" for _ in range(r.randint(1, 4))) + f"\ndef make(d): {r.choice(['return ', ''])}Box(make(d - 1), {r.choice(['make(1)', 'None', '()'])})" + r.choice([" if d > 0 else Box()", ""]) + f"\nprint(walk(make({r.randint(0, 3)})))\n"
    elif kind == 2:     # two call each other
        o += f"def a(x, k):\n    y = {use('x')}\n    if k == 0: return y\n    return b({use('y')}, k - 1)\ndef b(x, k):\n    z = {use('x')}\n    a(z, k - 1)\n    return a({use('x')}, k - 1)\nprint(a({r.choice(['[]', 'None', 'Box()'])}, 3))\n"
    else:               # methods, through a function that is a default
        o += f"class C:\n    def m(self, x, g=None):\n        t = {use('x')}\n        self.v = t\n        return self.m({use('t')}) + self.m({use('x')})\n    def n(self, x, h=len): return h({use('x')})\nc = C()\nprint(c.{r.choice(['m', 'n'])}({r.choice(['[]', 'None', 'Box()', 'c'])}))\n"
    return o
def right(r):
    """a program that Python runs: something without a type goes down through all levels, by several ways, and gets its type at the bottom or on the way back"""
    depth = r.choice([1, 2, 3, 5, 8, 12, 19]); start = r.choice(["[]", "None", "{}"]); ways = r.randint(1, 3)
    end = {"[]": ["x.append(7)\n    return x", "return x + [1.5]", "x.append('t')\n    return len(x)"], "None": ["return 5 if x is None else x", "return [x, 3]", "return x or 'none'"], "{}": ["x['k'] = 2\n    return x", "x[4] = [1]\n    return len(x)"]}[start]
    o = f"def f0(x):\n    {r.choice(end)}\n"
    for k in range(1, depth):
        hand = r.choice(["x", "x", "y"]); first = f"    y = {start if hand == 'y' else r.choice(['[]', 'None', '0'])}\n"
        calls = "".join(f"    {r.choice(['z = ', 'w = ', ''])}f{max(0, k - 1 - r.randrange(2))}({hand})\n" for _ in range(ways - 1)); o += f"def f{k}(x):\n{first}{calls}    return f{k - 1}({hand})\n"
    if r.random() < .5: o += f"class Keep:\n    def __init__(self):\n        self.v = {start}\n    def go(self): return f{depth - 1}(self.v)\nprint(Keep().go())\n"
    return o + f"q = {start}\nprint(f{depth - 1}(q))\nprint(f{depth - 1}({start}))\n"
def ask(cypra, std, f):
    start = time.time()
    try: p = subprocess.run([cypra, "check", str(f)], capture_output=True, timeout=LIMIT, env=dict(os.environ, CYPRA_STD=str(std), NO_COLOR="1")); return p.returncode, time.time() - start, (p.stdout + p.stderr).decode("utf-8", "replace")
    except subprocess.TimeoutExpired: return None, time.time() - start, ""
STD = os.environ.get("CYPRA_STD", str(ROOT / "std")); OLD_STD = os.environ.get("OLD_STD", os.path.join(os.path.dirname(OLD), "std")); both = 0
bad = 0; worst = 0.0; ends = {}
with tempfile.TemporaryDirectory() as t:
    f = pathlib.Path(t) / "p.cyp"
    for s in range(SEED, SEED + N):
        good = s % 3 == 0; text = (right if good else program)(random.Random(s)); f.write_text(text, encoding="utf-8", newline="\n"); code, t1, said = ask(CYPRA, STD, f)
        worst = max(worst, t1); ends[code] = ends.get(code, 0) + 1; why = None
        if code not in (0, 1): why = "no answer after %g s" % LIMIT if code is None else "exit %d" % code
        elif OLD:
            was = ask(OLD, OLD_STD, f)[0]; both += was == 0
            if was == 0 and code: why = "the old compiler accepts it: " + said.split("\n")[0]
        elif good and code: why = "refused: " + said.split("\n")[0]
        if why: bad += 1; print(f"seed {s}: {why}\n{text if bad < 4 else ''}", flush=True)
print(f"{N} programs, {bad} wrong, slowest {worst:.1f} s, ends {ends}" + (f", accepted by both {both}" if OLD else "")); sys.exit(bad > 0)
