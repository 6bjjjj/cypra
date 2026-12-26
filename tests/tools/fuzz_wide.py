#!/usr/bin/env python3
"""Random programs with loops over numbers, for the versions that a program has for newer processors (compiler/src/cgen/wide.rs).

    python tests/tools/fuzz_wide.py [path to cypra] [-n PROGRAMS] [-s FIRST_SEED] [-j JOBS] [-k]

Every program is built like one that is given to others and run as the processor allows and with CYPRA_CPU=basic; it is compiled again without any optimisation
(--debug); programs with int and float only (every second one) also run in CPython. All have to print the same, to the last bit. -k keeps the programs that differ."""
import concurrent.futures as cf, os, pathlib, random, re, subprocess, sys, tempfile

ROOT = pathlib.Path(__file__).resolve().parents[2]; A = sys.argv[1:]
def take(n, d):
    if n not in A: return d
    i = A.index(n); v = A[i + 1]; del A[i:i + 2]; return int(v)
COUNT, FIRST, JOBS = take("-n", 40), take("-s", 1), take("-j", 2); KEEP = "-k" in A; A = [a for a in A if a != "-k"]
CYPRA = os.path.abspath(A[0] if A else os.environ.get("CYPRA", str(ROOT / "build/bin/cypra.exe")))
SIZED = {"u8": (0, 255), "i16": (-32768, 32767), "u16": (0, 65535), "i32": (-2**31, 2**31 - 1), "u32": (0, 2**32 - 1), "u64": (0, 2**64 - 1), "i64": (-2**63, 2**63 - 1), "f32": None}

class Program:
    def __init__(self, seed):
        self.r = random.Random(seed); self.plain = seed % 2 == 0; self.n = 0
    def number(self, t):
        r = self.r
        if t == "float": return repr(r.choice([0.5, 2.0, -1.25, 0.1, 3.0, 1e-3, r.uniform(-9, 9)]))
        if t == "f32": return f"f32({r.choice([0.5, 2.0, 0.25, -1.5, 0.1])})"
        k = r.choice([0, 1, 2, 3, 5, 7, 15, 100, 127])
        return str(k) if t == "int" else f"{t}({k})"
    # an expression of type t from the elements in `have`: a list of (text, type)
    def expr(self, t, have, depth):
        r = self.r; same = [h for h, k in have if k == t]
        if depth <= 0 or r.random() < 0.12: return r.choice(same) if same and r.random() < 0.8 else self.number(t)
        e = lambda k=t: self.expr(k, have, depth - 1)
        if r.random() < 0.12: return f"({e()} if {self.test(have, depth - 1)} else {e()})"
        if r.random() < 0.1: return f"{r.choice(['min', 'max'])}({e()}, {e()})"
        if t in ("float", "f32"):
            others = [h for h, k in have if k not in (t, "float", "f32")]
            if others and r.random() < 0.15: return f"{t}({r.choice(others)})"
            if t == "float" and r.random() < 0.08: return f"float({r.choice(['math.floor', 'math.ceil'])}(max(-1e9, min(1e9, {e()}))))"
            if r.random() < 0.08: return f"abs({e()})"
            if r.random() < 0.06: return f"({e()} / {t}({r.choice([2.0, 3.0, 7.5])}))"
            return f"({e()} {r.choice('+-*')} {e()})"
        if t == "int":  # stays below 2 ** 40, so that nothing overflows
            k = r.randrange(8)
            if k == 0: return f"(({e()} & 0xFFFF) * ({e()} & 0xFFF))"
            if k == 1: return f"({e()} >> {r.randrange(1, 9)})"
            if k == 2: return f"(({e()} & 0xFFFFF) << {r.randrange(1, 9)})"
            if k == 3: return f"({e()} {r.choice(['// 7', '% 13', '// 8', '% 16', '// 255'])})"
            if k == 4: return f"({e()}).bit_count()"
            if k == 5: return f"(({e()} & 0xFFFFFFFF) {r.choice('+-')} ({e()} & 0xFFFFFFFF))"
            return f"({e()} {r.choice('&|^')} {e()})"
        bits = int(t[1:]); k = r.randrange(7)
        if k == 0: return f"({e()} >> {r.randrange(1, min(bits, 12))})"
        if k == 1 and t == "u64": return f"u64(({e()}).bit_count())"
        small = [h for h, k2 in have if k2 in SIZED and k2[0] == "u" and int(k2[1:]) < bits]
        if k == 2 and small: return f"{t}({r.choice(small)})"
        if k < 5: return f"({e()} {r.choice(['+%', '-%', '*%'])} {e()})"
        return f"({e()} {r.choice('&|^')} {e()})"
    def test(self, have, depth):
        k = self.r.choice([k for _, k in have]); return f"{self.expr(k, have, depth)} {self.r.choice(['<', '<=', '>', '==', '!='])} {self.expr(k, have, depth)}"
    def function(self):
        r = self.r; self.n += 1; name = f"f{self.n}"; kinds = ["float", "int"] if self.plain else [*SIZED, "float"]
        ts = [r.choice(kinds) for _ in range(r.randint(1, 3))]; out = r.choice(ts if r.random() < 0.7 else kinds); args = [f"a{i}" for i in range(len(ts))]
        shift = r.choice([0, 0, 0, 1, 2]); step = r.choice([1, 1, 1, 2]); depth = r.randint(1, 3)
        have = [(f"a{i}[i{f' + {shift}' if shift and r.random() < 0.5 else ''}]", t) for i, t in enumerate(ts)]
        sig = ", ".join(f"{a}: list[{t}]" for a, t in zip(args, ts)); body = []; form = r.randrange(5); helper = ""
        end = f"len(o) - {shift}" if shift else "len(o)"; rng = f"range({end})" if step == 1 else f"range(0, {end}, {step})"
        if form <= 2:
            x = self.expr(out, have, depth)
            if form == 1:   # through a small function
                helper = f"def g{self.n}({', '.join(f'x{i}: {t}' for i, t in enumerate(ts))}) -> {out}: return {self.expr(out, [(f'x{i}', t) for i, t in enumerate(ts)], depth)}\n"; x = f"g{self.n}({', '.join(h for h, _ in have)})"
            body = [f"for i in {rng}:", *([f"    if {self.test(have, 1)}: o[i] = {x}"] if form == 2 else [f"    o[i] = {x}"])]; ret = ""
        elif form == 3:     # sums
            t = out if out in ("float", "int") else "float" if out == "f32" else "int"
            if t == "float": body = ["s = 0.0", f"for i in {rng}: s += {self.expr('float', have, depth)}", "return s"]
            else: body = ["s = 0", f"for i in {rng}: s += {'int(' + self.expr(out, have, depth) + ' & ' + out + '(127))' if out != 'int' else '(' + self.expr('int', have, depth) + ' & 0xFFFFFF)'}", "return s"]
            ret = t
        else:               # rows, one after the other, with two loops inside
            body = ["w = max(1, len(o) // 4)", f"for y in range(len(o) // w):", f"    for i in range(y * w, y * w + w - {shift}): o[i] = {self.expr(out, have, depth)}", f"    for i in range(y * w, y * w + w - {shift}): o[i] = {self.expr(out, have + [('o[i]', out)], 1)}"]; ret = ""
        return name, ts, out, ret, helper + f"def {name}({sig}, o: list[{out}]){' -> ' + ret if ret else ''}:\n" + "".join(f"    {b}\n" for b in body)
    def data(self, t, n):
        r = self.r; a, b = r.randrange(1, 10**6) | 1, r.randrange(10**6)
        if t == "float": return f"[(i * {a} + {b}) % 1009 / {r.choice([1.0, 7.0, 64.0])} - {r.choice([0.0, 50.0])} for i in range({n})]"
        if t == "int": return f"[(i * {a} + {b}) % {r.choice([256, 65536, 10**9 + 7])} - {r.choice([0, 1000])} for i in range({n})]"
        if t == "f32": return f"[f32((i * {a} + {b}) % 1009) / f32(8.0) for i in range({n})]"
        lo, hi = SIZED[t]; m = min(hi - lo + 1, 2**61)
        return f"[{t}((i * {a * 2654435761 % m} + {b}) % {m}{f' - {-lo}' if lo and m < 2**61 else ''}) for i in range({n})]"
    def text(self):
        r = self.r; fs = [self.function() for _ in range(8)]
        show = "def show(name: str, x):\n    print(name, x)\n"; o = "import math\n" + "".join(f[-1] for f in fs) + show; cases = 0
        for name, ts, out, ret, _ in fs:
            for n in r.sample([0, 1, 2, 3, 5, 7, 8, 9, 15, 16, 17, 31, 32, 33, 40, 63, 64, 65, 100, 130, 257], 4):
                short = n > 3 and r.random() < 0.12      # an index error in the middle
                cases += 1; o += f"def case{cases}():\n" + "".join(f"    a{i}: list[{t}] = {self.data(t, n - (2 if short and i == 0 else 0))}\n" for i, t in enumerate(ts)) + f"    o: list[{out}] = {self.data(out, n)}\n"
                alias = "o" if out == ts[0] and r.random() < 0.25 else "a0"; args = ", ".join([alias, *[f"a{i}" for i in range(1, len(ts))], "o"])
                o += f"    try: {'show(' + repr(name) + ', ' if ret else ''}{name}({args}){')' if ret else ''}\n    except (IndexError, ValueError, OverflowError) as e: print('{name}', 'error')\n    show('{name} {n}', o)\n"
        return o + "".join(f"case{k + 1}()\n" for k in range(cases))

def run(cmd, d, **env):
    p = subprocess.run(cmd, cwd=d, env=dict(os.environ, CYPRA_STD=str(ROOT / "std"), NO_COLOR="1", **env), capture_output=True, encoding="utf-8", errors="replace", stdin=subprocess.DEVNULL, timeout=600)
    return p.returncode, "\n".join(l for l in (p.stdout + p.stderr).splitlines() if "preparing the runtime" not in l)
def one(seed):
    p = Program(seed); text = p.text()
    with tempfile.TemporaryDirectory() as t:
        f = pathlib.Path(t) / f"w{seed}.cyp"; f.write_text(text, encoding="utf-8", newline="\n"); exe = str(pathlib.Path(t) / ("w.exe" if os.name == "nt" else "w"))
        b = run([CYPRA, "build", f.name, "-o", exe], t)
        if b[0]: return seed, "does not compile: " + b[1][:600], text
        c = run([CYPRA, "build", "--emit-c", f.name], t)[1]; wide = c.count("_w(") and len(set(re.findall(r"CY_V3 [^;\n]*\b(\w+_w)\(", c)))
        got = {"this processor": run([exe], t), "basic": run([exe], t, CYPRA_CPU="basic"), "no optimisation": run([CYPRA, "run", "--debug", f.name], t)}
        if p.plain: got["CPython"] = run([sys.executable, "-W", "ignore", f.name], t)
        first = got["this processor"]
        for k, g in got.items():
            if g != first:
                x, y = first[1].splitlines(), g[1].splitlines(); i = next((i for i, (u, v) in enumerate(zip(x, y)) if u != v), min(len(x), len(y)))
                return seed, f"differs from '{k}' in line {i + 1}, exit {first[0]} and {g[0]}\n  {(x[i] if i < len(x) else '<end>')[:300]}\n  {(y[i] if i < len(y) else '<end>')[:300]}", text
        return seed, None, wide
bad = wide = 0
with cf.ThreadPoolExecutor(JOBS) as ex:
    for seed, e, x in ex.map(one, range(FIRST, FIRST + COUNT)):
        if e is None: wide += x; continue
        bad += 1; print(f"seed {seed}: {e}", flush=True)
        if KEEP: pathlib.Path(f"fuzz_wide_{seed}.cyp").write_text(x, encoding="utf-8", newline="\n")
print(f"{COUNT} programs, {bad} differ; {wide} functions had a version for newer processors"); sys.exit(bad > 0)
