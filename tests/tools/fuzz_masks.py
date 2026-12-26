#!/usr/bin/env python3
"""Loops whose rounds hold a loop of their own with a different number of steps each (compiler/src/cgen/masks.rs): random programs with lanes, without them, and in
CPython. The results have to be the same to the last bit, with every error at the same place.

    python tests/tools/fuzz_masks.py [CYPRA] [-n PROGRAMS] [-s SEED] [-j JOBS] [-v LEVELS] [--cores]      --cores: also with loops shared out in
    pieces of 3, 16 or 40 rounds (CY_SHARE), in which the lanes have to do their part; LEVELS: values for CYPRA_CPU, by default v2,v3,v4 (a level that this processor does not have is the highest that it has)"""
import os, pathlib, random, re, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
sys.path.insert(0, str(pathlib.Path(__file__).resolve().parent)); from limited import run as limited
ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return type(d)(v)
N, SEED, JOBS, LEVELS = take("-n", 100), take("-s", 1), take("-j", 2), take("-v", "v2,v3,v4").split(","); CORES = "--cores" in A; A = [a for a in A if a != "--cores"]; CYPRA = os.path.abspath(A[0] if A else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))

class Make:
    def __init__(self, seed): self.r = random.Random(seed); self.n = 0; self.funcs = []; self.calls = []
    def p(self, x): return self.r.random() < x
    def f(self, d, F, I):       # a float
        r = self.r
        if d <= 0 or self.p(.2): return r.choice(F) if F and self.p(.7) else r.choice(["0.5", "1.0", "-0.0", "2.0", "1e-3", "0.25", "-1.5", "3.7", "1e300"] if self.p(.3) else ["0.5", "0.9", "-0.3", "1.1"])
        k = r.randrange(16); a = lambda: self.f(d - 1, F, I)
        if k < 3: return f"({a()} + {a()})"
        if k < 5: return f"({a()} - {a()})"
        if k < 8: return f"({a()} * {a()})"
        if k == 8: return f"({a()} / {r.choice(['2.0', '3.0', a(), a()])})"
        if k == 9: return f"abs({a()})"
        if k == 10: return f"{r.choice(['min', 'max'])}({a()}, {a()})"
        if k == 11: return f"({a()} if {self.c(d - 1, F, I)} else {a()})"
        if k == 12: return f"sqrt({r.choice([f'abs({a()})', f'{a()} ** 2', a()])})"
        if k == 13 and I: return f"float({r.choice(I)})"
        if k == 14 and I: return f"({r.choice(I)} * {a()})"
        return f"(-{a()})" if self.p(.5) or not self.p(.3) else f"sin({a()})"
    def i(self, d, F, I):       # an int that stays small: every result is cut
        r = self.r
        if d <= 0 or self.p(.25): return r.choice(I) if I and self.p(.75) else str(r.choice([0, 1, 2, 3, 5, 7, 16, 100, -1, -4]))
        k = r.randrange(13); a = lambda: self.i(d - 1, F, I)
        if k < 3: return f"({a()} + {a()})"
        if k < 5: return f"({a()} - {a()})"
        if k == 5: return f"({a()} * {r.choice(['2', '3', '-5'])})"
        if k == 6: return f"({a()} // {r.choice(['2', '4', '3', '10', a()])})"
        if k == 7: return f"({a()} % {r.choice(['2', '8', '3', '7', a()])})"
        if k == 8: return f"({a()} {r.choice('&|^')} {a()})"
        if k == 9: return f"({a()} {r.choice(['<<', '>>'])} {r.randint(0, 3)})"
        if k == 10: return f"abs({a()})"
        if k == 11: return f"({a()} if {self.c(d - 1, F, I)} else {a()})"
        return f"{r.choice(['min', 'max'])}({a()}, {a()})"
    def c(self, d, F, I):       # a condition
        r = self.r; k = r.randrange(10)
        if d > 0 and k == 0: return f"({self.c(d - 1, F, I)} {r.choice(['and', 'or'])} {self.c(d - 1, F, I)})"
        if d > 0 and k == 1: return f"(not {self.c(d - 1, F, I)})"
        if I and k < 5: return f"{self.i(min(d, 1), F, I)} {r.choice(['<', '<=', '>', '>=', '==', '!='])} {self.i(min(d, 1), F, I)}"
        return f"{self.f(min(d, 1), F, I)} {r.choice(['<', '<=', '>', '>=', '=='])} {self.f(min(d, 1), F, I)}"
    def line(self, t, F, I, W, d):
        r = self.r; k = r.randrange(10); fs = [v for v in F if v in W]; js = [v for v in I if v in W]
        if fs and (k < 6 or not js):
            v = r.choice(fs)
            if k == 0 and len(fs) > 1:
                w = r.choice([x for x in fs if x != v]); return [f"{t}{v}, {w} = {self.f(d, F, I)}, {self.f(d, F, I)}"]
            return [f"{t}{v} {r.choice(['+=', '-=', '*='])} {self.f(1, F, I)}"] if k < 3 else [f"{t}{v} = {self.f(d, F, I)}"]
        if js: v = r.choice(js); return [f"{t}{v} = ({self.i(d, F, I)}) % {r.choice([64, 1000, 97])}"] if k < 9 else [f"{t}{v} += 1"]
        return [f"{t}pass"]
    def body(self, t, F, I, W, loop, ret, d):   # statements of a loop or function; loop: may use break and continue; ret: "f" or "i": may return
        r = self.r; o = []
        for _ in range(r.randint(1, 4)):
            k = r.randrange(12)
            if k < 6 or d <= 0: o += self.line(t, F, I, W, 2)
            elif k < 9:
                out = ["break"] * 3 + ["continue"] if loop else []
                if ret: out.append(f"return {self.f(1, F, I) if ret == 'f' else self.i(1, F, I)}")
                if self.p(.05): out.append("raise ValueError('odd')")
                o.append(f"{t}if {self.c(1, F, I)}:"); o += [f"{t}    {r.choice(out)}"] if out and self.p(.55) else self.body(t + "    ", F, I, W, loop, ret, d - 1)
                if self.p(.3): o.append(f"{t}else:"); o += self.body(t + "    ", F, I, W, loop, ret, d - 1)
            else: o += self.loop(t, F, I, W, ret, d - 1)
        return o
    def loop(self, t, F, I, W, ret, d):
        r = self.r; self.n += 1; n = f"n{self.n}"; k = r.randrange(4); most = r.choice([3, 10, 25, 60])
        if k == 0: return [f"{t}for {n} in range({r.choice(['', '1, '])}{r.choice([most, r.choice(I) if I else most])}):"] + self.body(t + "    ", F, I + [n], W, True, ret, d) + ([f"{t}    if {self.c(1, F, I)}: break"] if self.p(.7) else [])
        return [f"{t}{n} = 0", f"{t}while {self.c(1, F, I)} and {n} < {most}:" if k < 3 else f"{t}while True:", f"{t}    {n} += 1"] + ([f"{t}    if {n} > {most} or {self.c(1, F, I)}: break"] if k == 3 else []) + self.body(t + "    ", F, I + [n], W, True, ret, d)
    def func(self):
        r = self.r; k = len(self.funcs); ret = r.choice("ffi"); nf, ni = r.randint(1, 3), r.randint(0, 2); F, I = [f"a{j}" for j in range(nf)], [f"k{j}" for j in range(ni)]; L = [f"b{j}" for j in range(r.randint(0, 2))]
        o = [f"def g{k}({', '.join(F + I)}):"] + [f"    {v} = {self.f(1, F, I)}" for v in L]; W = L + [v for v in F + I if self.p(.6)]
        o += self.loop("    ", F + L, I, W, ret, 1) + [f"    return {self.f(1, F + L, I) if ret == 'f' else self.i(1, F, I)}"]; self.funcs.append(o); self.calls.append((k, nf, ni, ret))
    def call(self, F, I):
        k, nf, ni, ret = self.r.choice(self.calls); return f"g{k}({', '.join([self.f(1, F, I) for _ in range(nf)] + [self.i(1, F, I) for _ in range(ni)])})", ret
    def program(self):
        r = self.r
        for _ in range(r.randint(0, 2)): self.func()
        o = ["from math import sqrt, sin", "class Env:", "    def __init__(self): self.w = 0.75; self.k = 3", "xs = [i * 0.37 - 4.0 for i in range(50)]"] + sum(self.funcs, [])
        o += ["def run(size, p, q, env, xs):", "    total = 0.0", "    n = 0", "    out = []"]; T = "        "; fs = [f"f{j}" for j in range(r.randint(1, 4))]; js = [f"i{j}" for j in range(r.randint(0, 2))]
        late = self.p(.35)
        if late: o += [f"    {v} = 0.0" for v in fs] + [f"    {v} = 0" for v in js]
        o.append(f"    for x in range({r.choice(['size', 'size', '1, size', '-3, size', 'size - 5, size'])}):"); F, I = ["p", "env.w"], ["x", "q", "env.k"]
        if self.p(.15): o.append(f"{T}if {self.c(1, F, I)}: {r.choice(['continue', 'continue', 'break'])}")
        for v in fs: o.append(f"{T}{v} = {r.choice(['x / size', 'x * 0.1', self.f(1, F, I), f'xs[x % 50]' if self.p(.5) else '0.0'])}"); F.append(v)
        for v in js: o.append(f"{T}{v} = {self.i(1, F, I)}"); I.append(v)
        W = fs + js; how = r.randrange(3) if self.calls else 0
        if how != 1: o += self.loop(T, F, I, W, None, 2)
        if how >= 1:
            c, ret = self.call(F, I); v = r.choice([v for v in (fs if ret == "f" else js) or fs]); c = f"float({c})" if v in fs and ret == "i" else c; o.append(r.choice([f"{T}{v} = {c}", f"{T}total += {c}", f"{T}out.append(float({c}))", f"{T}if {self.c(0, F, I)}: total += {c}"]))
        for _ in range(r.randint(1, 4)):
            o.append(T + r.choice([f"total += {r.choice(fs)}", f"n += {self.i(1, F, I)}", f"out.append({r.choice(fs)})", f"if {self.c(1, F, I)}: n += 1", f"if len(out) < 6: print(x, {', '.join(W)})", f"if {self.c(1, F, I)}: {r.choice(['break', 'continue', 'env.k += 1', 'q += 1', 'p += 0.5'])}", f"n = (n * 31 + {self.i(1, F, I)}) % 1000003"]))
        o += [f"    print(total, n, len(out), out[-3:], q, p{''.join(', ' + v for v in W) if late else ''})", "    return total"]
        o += [f"def main():", f"    for size in ({r.choice([0, 1, 2, 7])}, {r.choice([15, 16, 17, 33])}, {r.choice([50, 90])}):", "        env = Env()", f"        try: print(run(size, {self.f(0, [], [])}, {r.choice([1, 3, 9])}, env, xs))", "        except (ZeroDivisionError, ValueError, OverflowError) as e: print(type(e).__name__, env.k)", "main()"]
        return "\n".join(o) + "\n"
def one(seed):
    text = Make(seed).program(); env = dict(os.environ, NO_COLOR="1", CYPRA_STD=os.environ.get("CYPRA_STD", str(ROOT / "std")))
    with tempfile.TemporaryDirectory() as t:
        p = pathlib.Path(t) / "p.py"; p.write_text(text, encoding="utf-8", newline="\n"); go = lambda c, **k: limited(c, 120, env=dict(env, **k))
        want = go([sys.executable, str(p)])
        if want is None: return seed, "slow", "", text
        got = [("off", go([CYPRA, "run", str(p)], CYPRA_MASKS="off"))] + [(v, go([CYPRA, "run", str(p)], CYPRA_MASKS="always", CYPRA_CPU=v)) for v in LEVELS]
        if CORES: got += [(f"on several cores, lanes {m}", go([CYPRA, "run", "--cores", str(p)], CYPRA_MASKS=m, CY_SHARE=str([3, 16, 40][seed % 3]))) for m in ("off", "always")]
        for name, g in got:
            if g is None: return seed, "BAD", f"Python ends, this does not (120 s): lanes {name}", text
        c = go([CYPRA, "build", "--emit-c", str(p)], CYPRA_MASKS="always"); lanes = c is not None and c.stdout.count("static BgPace")
    first = got[0][1]
    if first.returncode and "error: " in first.stderr and not first.stdout: return seed, "refused", first.stderr.split("error: ", 1)[1].split("\n")[0], text
    # what goes wrong on several cores without lanes, too, is not the fault of lanes
    if CORES and (got[-2][1].returncode, got[-2][1].stdout) != (first.returncode, first.stdout):
        both = (got[-2][1].returncode, got[-2][1].stdout) == (got[-1][1].returncode, got[-1][1].stdout); return seed, "cores" if both else "BAD", "on several cores: other than on one, " + ("with lanes and without" if both else "and lanes give a third result"), text
    for name, g in got[1:]:
        if (g.returncode, g.stdout) != (first.returncode, first.stdout): return seed, "BAD", f"with lanes ({name}) other than without\n--- off, exit {first.returncode}\n{first.stdout[-600:]}{first.stderr[-300:]}\n--- {name}, exit {g.returncode}\n{g.stdout[-600:]}{g.stderr[-900:]}", text
    if first.stdout != want.stdout and "OverflowError" not in first.stdout + want.stdout: return seed, "PYTHON", f"--- python\n{want.stdout[-600:]}{want.stderr[-300:]}\n--- cypra\n{first.stdout[-600:]}{first.stderr[-300:]}", text
    return seed, "lanes" if lanes else "none", "", text
if __name__ == "__main__":
    count = {}; shown = 0; why = {}
    with ThreadPoolExecutor(JOBS) as ex:
        for seed, kind, note, text in ex.map(one, range(SEED, SEED + N)):
            count[kind] = count.get(kind, 0) + 1
            if kind == "refused": why[note] = why.get(note, 0) + 1
            if kind in ("BAD", "PYTHON"):
                shown += 1; print(f"seed {seed}: {kind} {note if shown < 6 else note[:80]}", flush=True)
                if shown < 4: print(text, flush=True)
    print(f"{N} programs: {count}" + (" (cores: --cores gives another result than one core, with lanes and without)" if count.get("cores") else "")); [print(f"   {n} x {m}") for m, n in sorted(why.items(), key=lambda x: -x[1])[:8]]; sys.exit(1 if count.get("BAD") or count.get("PYTHON") else 0)
