"""Random functions whose loops the compiler rewrites as a whole, compared with CPython to the last bit:
  sums of floats next to whole numbers, bytes and bools, under conditions, with errors in the middle   (cgen/order.rs, blocks.rs, narrow.rs)
  fields of objects that a round reads and writes, also when two variables hold the same object        (cgen/early.rs, stmts.rs)
  lists that only one function knows: elements that move, parts that turn, stacks, lists that grow     (list.h, cgen/own.rs, handy.rs)

usage: python tests/tools/random_rounds.py CYPRA FIRST_SEED END_SEED [-j N] [-m on,off,plain,basic,debug,stress] [-k FOLDER]      needs CYPRA_STD
`off`: without order, early and handy; `plain`: CYPRA_LOOPS=off; `stress`: the collector runs all the time. Differences are kept in FOLDER."""
import os, random, subprocess, sys, tempfile
from concurrent.futures import ThreadPoolExecutor
HEAD = '''from math import sqrt, floor, isnan, copysign, inf, nan
class Body:
    def __init__(self, x: float, y: float, z: float, u: float, v: float, w: float, m: float, n: int):
        self.x = x
        self.y = y
        self.z = z
        self.u = u
        self.v = v
        self.w = w
        self.m = m
        self.n = n
    def show(self) -> str: return f"{num(self.x)} {num(self.y)} {num(self.z)} {num(self.u)} {num(self.v)} {num(self.w)} {num(self.m)} {self.n}"
def num(x: float) -> str: return "nan" if isnan(x) else ("-" if copysign(1.0, x) < 0 else "") + repr(abs(x))
def bodies(n: int, k: int) -> list[Body]: return [Body(i * 0.5 + k, i * 1.25 - k, (i * 7 + k) % 5 + 0.1, 0.1 * i, -0.2 * i, 0.3, 1.0 + i, i + k) for i in range(n)]
def check(xs: list[int]) -> str:
    h = len(xs)
    for x in xs: h = (h * 31 + x) % 1000000007
    return f"{len(xs)} {h}"
'''
def program(seed, functions=12):
    r = random.Random(seed); out = [HEAD]; calls = []
    def whole(k=2):
        if k == 0 or r.random() < .25: return r.choice(["i", "i", "ks[i]", "a", "c", "int(bs[i])", str(r.randrange(-9, 40))])
        o = r.choice(["+", "+", "-", "*", "*", "//", "%", "&", ">>"]); x = whole(k - 1)
        if o in ("//", "%"): return f"({x} {o} {r.choice(['2', '3', '7', '16', '-5', '100'])})"
        if o == ">>": return f"({x} >> {r.randrange(1, 5)})"
        return f"({x} {o} {whole(k - 1)})"
    def real(k=2):
        w = r.random()
        if k == 0 or w < .15: return r.choice(["us[i]", "us[i]", "p", "0.1", "2.5", "-0.0"])
        if w < .30: return f"{whole()} * {r.choice(['0.1', '0.5', 'us[i]', 'p'])}"
        if w < .42: return f"{whole()} / {r.choice(['7', '3', '(i + 1)', '(a * a + i + 1)', '2.0'])}"
        if w < .52: return f"1.0 / ({whole(1)} * {whole(1)} * 2 + 1)"
        if w < .58: return f"sqrt(abs({real(k - 1)}))"
        if w < .64: return f"1.0 / (i - c)"
        if w < .70: return f"float({whole()})"
        return f"({real(k - 1)} {r.choice('+-*')} {real(k - 1)})"
    def cond(): return r.choice(["fs[i]", "us[i] > p", f"{whole(1)} % 3 == 0", f"{whole(1)} > {r.randrange(0, 60)}", "i % 7 == a", "ks[i] < 0", "ks[i] > 5000"])
    def sums(f):
        T = ["s", "t", "w"][:r.choice([1, 1, 2, 3])]; L = []
        def add(p):
            v = r.choice(T); o = r.choice(["+=", "+=", "-="]); x = real()
            L.append(f"{p}{v} {o} {x}" if r.random() < .8 else f"{p}{v} = {v} {o[0]} ({x})")
        def body(p, d):
            for _ in range(r.choice([1, 1, 2, 3])):
                if d and r.random() < .3:
                    L.append(f"{p}if {cond()}:"); body(p + "    ", d - 1)
                    if r.random() < .4: L.append(f"{p}else:"); body(p + "    ", 0)
                elif r.random() < .1: L.append(f"{p}n = (n + {whole(1)}) % 1009")
                elif r.random() < .05: L.append(f"{p}if s > 3.0: n += 1")
                elif r.random() < .12: L.append(f"{p}if {cond()}: continue")
                else: add(p)
        head = r.choice(["for i in range(len(us)):", "for i in range(len(us)):", "for i in range(a % 4, len(us)):", "for i, e_ in enumerate(us):"]); body("            ", 2)
        out.append(f"def f{f}(us: list[float], ks: list[int], bs: list[u8], fs: list[bool], a: int, c: int, p: float, s0: float) -> str:\n    s, t, w, n, i = s0, s0, 0.0, 0, 0\n    try:\n"
                   f"        {head}\n" + "\n".join(L) + "\n    except ZeroDivisionError: return f\"zero {i} {num(s)} {num(t)} {num(w)} {n}\"\n    return f\"{num(s)} {num(t)} {num(w)} {n}\"\n")
        for _ in range(5):
            n = r.choice([0, 1, 5, 8, 15, 16, 31, 32, 33, 47, 63, 64, 65, 96, 100, 130, 300, 1030, 1100])
            u = f"[(i * 37 % 11) * 0.3 - 1.0 for i in range({n})]"
            if n and r.random() < .3: u = f"[{r.choice(['inf', '-inf', 'nan', '1e308', '-0.0'])} if i == {r.randrange(n)} else i * 0.7 for i in range({n})]"
            calls.append(f"f{f}({u}, [(i * 7919) % 211 - 100 for i in range({n})], [u8(i * 31 % 256) for i in range({n})], [i * i % 5 < 2 for i in range({n})], {r.randrange(0, 9)}, {r.choice([-7, -7, -1, 3, 32, 40, 99])}, {r.choice(['0.25', '-1.5', '3.0'])}, {r.choice(['0.0', '-0.0', '1.0', '1e300', 'nan'])})")
    def fields(f):
        F, V = ["x", "y", "z", "u", "v", "w", "m"], ["a", "b", "c"]; L = []
        def ref(): return f"{r.choice(V)}.{r.choice(F)}"
        def e(k=2):
            if k == 0 or r.random() < .3: return r.choice([ref(), ref(), ref(), "d", "q", "0.5"])
            return f"({e(k - 1)} {r.choice('+-*')} {e(k - 1)})" if r.random() < .85 else f"({e(k - 1)} if {ref()} > {ref()} else {e(k - 1)})"
        def st(p):
            w = r.random()
            if w < .55: L.append(f"{p}{ref()} {r.choice(['+=', '-=', '+='])} {e()} * 0.01")
            elif w < .70: L.append(f"{p}{ref()} = {e()} * 0.5")
            elif w < .78: L.append(f"{p}q = {e()} * 0.1")
            elif w < .84: L.append(f"{p}{r.choice(V)}.n += {r.choice(['i', 'j', 'b.n % 7', '1'])}")
            elif w < .89: L.append(f"{p}{r.choice(['b', 'c'])} = bs[(j + {r.randrange(4)}) % len(bs)]")
            elif w < .93: L.append(f"{p}bs[j] = {r.choice(V)}")
            else: L.append(f"{p}if {ref()} > {ref()}:"); L.append(f"{p}    {ref()} -= {e()} * 0.02")
        inner = "                "
        for _ in range(r.randrange(3, 10)): st(inner)
        D = r.choice(["dt / (0.5 + a.x * a.x)", "a.x - b.x", "(a.y - b.y) * dt", "dt / (a.x - b.x)"])
        out.append(f"def f{f}(bs: list[Body], rounds: int, dt: float) -> str:\n    q = 0.0\n    try:\n      for _ in range(rounds):\n        for i in range(len(bs)):\n            a = bs[i]\n            for j in range({r.choice(['i + 1', '0', 'i'])}, len(bs)):\n"
                   f"                b = bs[j]\n                c = {r.choice(['a', 'b', 'bs[(i + j) % len(bs)]', 'bs[0]'])}\n                d = {D}\n" + "\n".join(L) +
                   "\n    except ZeroDivisionError: return \"zero \" + \" | \".join([b.show() for b in bs]) + num(q)\n    return \" | \".join([b.show() for b in bs]) + num(q)\n")
        for _ in range(3): calls.append(f"f{f}(bodies({r.randrange(1, 7)}, {r.randrange(5)}), {r.randrange(1, 5)}, {r.choice(['0.01', '0.5'])})")
    def lists(f):
        L = []; p = "        "
        for _ in range(r.randrange(2, 8)):
            v = r.choice(["xs", "ys"]); i, k = (r.choice(["i % 7", "0", "-1", "-2", "i % (len(xs) + 1)", "len(ys)", "k", "i * 3 % 11 - 5"]) for _ in range(2)); w = r.random()
            if w < .22: L.append(f"{p}if {v}: {v}.insert({i}, {v}.pop({r.choice(['', '0', '-1', f'i % len({v})'])}))")
            elif w < .28: L.append(f"{p}if xs: ys.insert({i}, xs.pop(0))")
            elif w < .42: L.append(f"{p}k = {r.choice([i, 'i % 9', 'len(xs) - 1', 'len(xs) // 2'])}\n{p}if len({v}) < 9000: {v}[:k + 1] = {v}[k::-1]")
            elif w < .50: L.append(f"{p}if len({v}) < 9000: {v}[1:k + 1] = {v}[k:0:-1]")
            elif w < .64: L.append(f"{p}for q in range({r.choice(['3', 'i % 5', '40', 'i % 3 * 900'])}): {v}.append(q * i % 1009)")
            elif w < .74: L.append(f"{p}while len({v}) > {r.choice(['2', '20', '300'])}: k += {v}.pop() % 3")
            elif w < .82: L.append(f"{p}if len({v}) < 9000: {v}.extend({v})")
            elif w < .88: L.append(f"{p}{v} = [x + 1 for x in {r.choice(['xs', 'ys'])}{r.choice(['', ' if x % 3 != 1'])}]")
            elif w < .94: L.append(f"{p}if len({v}) > 1: {v}.append({v}.pop() + {v}.pop())")
            else: L.append(f"{p}{v}[{i}:{k}] = [i, k]")
            if r.random() < .5: L.append(f"{p}k = (k + len({v})) % 13")
        out.append(f"def f{f}(n: int, rounds: int) -> str:\n    xs, ys, k = [i * 5 % 17 for i in range(n)], [1, 2, 3], 0\n    for i in range(rounds):\n" + "\n".join(L) + "\n    return check(xs) + ' ' + check(ys) + f' {k}'\n")
        for _ in range(3): calls.append(f"f{f}({r.choice([0, 1, 4, 14, 16, 40, 3000])}, {r.choice([1, 5, 13, 30])})")
    for f in range(functions): r.choice([sums, sums, sums, fields, fields, lists])(f)
    return "\n".join(out) + "\n" + "\n".join(f"print({k}, {c})" for k, c in enumerate(calls)) + "\n"

MODES = {"on": ({}, []), "off": ({"CYPRA_OFF": "order,early,handy"}, []), "plain": ({"CYPRA_LOOPS": "off"}, []), "basic": ({"CYPRA_CPU": "basic"}, []), "debug": ({}, ["--debug"]), "native": ({}, ["--native"]), "stress": ({"CY_GC_STRESS": "4096"}, [])}
def main():
    a = sys.argv[1:]
    if len(a) < 3: sys.exit(__doc__)
    def opt(n, d):
        if n in a: i = a.index(n); v = a[i + 1]; del a[i:i + 2]; return v
        return d
    jobs, modes, keep = int(opt("-j", "2")), opt("-m", "on,off").split(","), opt("-k", "")
    cypra, lo, hi = a[0], int(a[1]), int(a[2])
    def one(seed):
        text = program(seed); bad = []
        with tempfile.TemporaryDirectory() as d:
            p, q = os.path.join(d, "p.cyp"), os.path.join(d, "q.py")
            open(p, "w", newline="\n").write(text)
            open(q, "w", newline="\n").write("u8 = int\n" + text.replace("list[u8]", "list[int]"))
            want = subprocess.run([sys.executable, q], capture_output=True, text=True)
            if want.returncode: return seed, [("python", want.stderr[-400:])], text
            for m in modes:
                env, args = MODES[m]; exe = os.path.join(d, m + ".exe")
                b = subprocess.run([cypra, "build", p, "-o", exe, *args], capture_output=True, text=True, env=dict(os.environ, **env))
                if b.returncode: bad.append((m, (b.stdout + b.stderr)[-600:])); continue
                g = subprocess.run([exe], capture_output=True, text=True, env=dict(os.environ, **env))
                if (g.stdout, g.returncode) != (want.stdout, 0):
                    x, y = want.stdout.splitlines(), g.stdout.splitlines(); k = next((i for i in range(len(x)) if i >= len(y) or x[i] != y[i]), len(x))
                    bad.append((m, f"line {k + 1}\n  CPython {x[k][:300] if k < len(x) else ''}\n  Cypra    {y[k][:300] if k < len(y) else ''} {g.stderr[-300:]}"))
        return seed, bad, text
    wrong = 0
    with ThreadPoolExecutor(jobs) as ex:
        for seed, bad, text in ex.map(one, range(lo, hi)):
            for m, t in bad: print(f"seed {seed}, {m}: {t}", flush=True)
            if bad:
                wrong += 1
                if keep: os.makedirs(keep, exist_ok=True); open(os.path.join(keep, f"rounds{seed}.cyp"), "w", newline="\n").write(text)
    print(f"{hi - lo} programs with {','.join(modes)}: {wrong} differ from CPython"); sys.exit(wrong > 0)
if __name__ == "__main__": main()
