#!/usr/bin/env python3
"""A call of a function that returns nothing is the value None, wherever a value can stand: random programs with such calls in every place, compared with CPython.

    python tests/tools/fuzz_nothing.py [CYPRA] [-n PROGRAMS] [-s SEED]      a program may be refused with a message (counted by message), but never do something else"""
import collections, os, pathlib, random, subprocess, sys, tempfile
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent)); from limited import run as limited
ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return type(d)(v)
N, SEED = take("-n", 100), take("-s", 1); CYPRA = os.path.abspath(A[0] if A else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
HEAD = """log = []
def f(x): log.append(x)
def g(x):
    if x > 2: return
    log.append(-x)
def h(x):
    for i in range(x): log.append(i)
    return None
class A:
    def m(self, x): log.append(x)
    def r(self, x): return self.m(x)
class B(A):
    def m(self, x): return super().m(x + 1)
a = A(); b = B()
def show(*v): print(*v, log[-3:], len(log))
def same(v): return v
"""
def call(r, d=0):
    n = r.randint(0, 5); c = r.choice([f"f({n})", f"g({n})", f"h({n})", f"a.m({n})", f"b.m({n})", f"a.r({n})", f"b.r({n})"])
    return c if d or r.random() < .7 else f"same({c})"
def program(r):
    o = HEAD; k = 0
    for _ in range(r.randint(2, 6)):
        c, d, n, k = call(r), call(r), r.randint(0, 5), k + 1
        o += r.choice([
            f"def u{k}(x):\n    if x > {n}: return {c}\n    return {r.choice(['None', d, ''])}\nshow(u{k}({r.randint(0, 9)}))\n", f"def u{k}(x): return {c}\nshow(u{k}(1))\n", f"x{k} = {c}\nshow(x{k}, x{k} is None)\n", f"show({c})\n", f"show({c} is None, {d} is not None)\n",
            f"show([{c}, {d}])\n", f"show(({c}, {n}))\n", f"show({c} or {n})\n", f"show({c} and {n})\n", f"show(not {c})\n", f"if {c}: show('yes')\nelse: show('no')\n", f"show([f(i) for i in range({n})])\n", f"show({c} if {n} > 2 else {d})\n",
            f"t{k} = lambda x: f(x)\nshow(t{k}({n}))\n", f"def u{k}(x):\n    try: return {c}\n    finally: log.append(99)\nshow(u{k}(1))\n", f"def u{k}(x): return u{k}(x - 1) if x > 0 else {c}\nshow(u{k}({n}))\n", f"show(str({c}), f'{{{c}}}')\n", f"show({c} == {d}, {c} == None)\n",
            f"def u{k}(x):\n    y = {c}\n    return y\nshow(u{k}(1))\n", f"def u{k}(x):\n    if x: return {c}\nshow(u{k}({n}))\n", f"z{k} = {{'k': {c}}}\nshow(z{k})\n", f"def u{k}(v=None): return v\nshow(u{k}({c}))\n", f"show(list(map(f, [1, {n}])))\n", f"for v in [{c}]: show(v)\n"])
    return o + "print(log)\n"
bad = 0; refused = collections.Counter(); ran = 0
with tempfile.TemporaryDirectory() as t:
    p = pathlib.Path(t) / "p.py"
    for s in range(SEED, SEED + N):
        text = program(random.Random(s)); p.write_text(text, encoding="utf-8", newline="\n"); env = dict(os.environ, NO_COLOR="1", CYPRA_STD=os.environ.get("CYPRA_STD", str(ROOT / "std")))
        want = limited([sys.executable, str(p)], 120); c = subprocess.run([CYPRA, "check", str(p)], capture_output=True, text=True, env=env)
        if c.returncode == 1: refused[(c.stdout + c.stderr).split("\n")[0].split("error: ", 1)[-1]] += 1; continue
        got = limited([CYPRA, "run", str(p)], 120, env=env); ran += 1
        if None in (want, got): bad += 1; print(f"seed {s}: does not end in 120 s: {'Python' if want is None else 'Cypra'}\n{text[len(HEAD):]}", flush=True); continue
        if (got.returncode, got.stdout) != (want.returncode, want.stdout): bad += 1; print(f"seed {s}: exit {got.returncode}, python {want.returncode}\n{text[len(HEAD):]}--- python\n{want.stdout}--- cypra\n{got.stdout}{got.stderr[-400:]}", flush=True)
print(f"{N} programs, {ran} ran, {bad} different, {sum(refused.values())} refused"); [print(f"   {n} x {m}") for m, n in refused.most_common(12)]; sys.exit(bad > 0)
