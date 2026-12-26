"""random_cores.py CYPRA FIRST COUNT [-j JOBS] [--keep FOLDER] [--share 1,2,3,16]     loops that run on all cores by themselves (--cores) and are left early, compared with CPython.

The rule that they prove: whatever a round sets and somebody reads behind the loop has the value of the round that ended the loop, whether it ended by `break`, by `return`, by an
exception that somebody catches, or because there were no more rounds.
Every program has functions with one loop each. A round sets variables of all kinds (numbers, texts, lists, tuples, objects, global variables, fields), always, sometimes, before or
behind the place where the loop is left, in inner loops, in conditions (:=). Read are they behind the loop, in its else block, in handlers, in `finally`, by the caller and by other
functions. Each program runs with the rounds shared out in several ways, one core and the memory of the threads under stress."""
import concurrent.futures as cf, os, random, re, subprocess, sys, tempfile
from pathlib import Path

HEAD = '''class Box:
    def __init__(self, v: int):
        self.v = v
        self.name = "box"
        self.items = [v]
    def show(self) -> str: return f"{self.v} {self.name} {self.items}"
g1 = 0
g2 = "none"
g3 = [0]
box = Box(1)
log: list[str] = []
def work(x: int) -> int:
    t = 0
    for k in range(x % 5 + 4): t += (x * k + 3) % 11
    return t
def text(x: int) -> str: return f"text {work(x)} of {x}"
def state() -> str: return f"{g1} {g2} {g3} {box.show()} {log[-3:]} {len(log)}"
def reset():
    global g1, g2, g3, box
    g1, g2, g3, box = 0, "none", [0], Box(1)
    log.clear()
'''
I = lambda s: ["    " + x for x in s]
INTS, OTHER = ["a", "b", "c", "d"], ["f", "s", "l", "t", "p"]

class Make:
    def __init__(self, r): self.r, self.k = r, 0
    def new(self, c): self.k += 1; return f"{c}{self.k}"
    def num(self, v, d=2):
        r = self.r; n = r.choice(v["ints"])
        flat = [lambda: n, lambda: str(r.randrange(1, 9)), lambda: f"work({n})", lambda: f"work({n})", lambda: "x"]
        if d == 0: return r.choice(flat)()
        a = lambda: self.num(v, d - 1)
        return r.choice(flat + [lambda: f"({a()} + {a()})", lambda: f"({a()} * {r.randrange(2, 5)} % 101)", lambda: f"({a()} - {a()})", lambda: f"max({a()}, {a()})", lambda: f"(work({n}) if {n} % 2 else {a()})"])()
    def cond(self, v):
        r = self.r; value = self.num(v, 1)
        return r.choice([lambda: "x > top", lambda: "x > top", lambda: "x >= top", lambda: "x == top", lambda: f"{self.num(v, 1)} % {r.randrange(5, 30)} == 1 and x > top // 2", lambda: f"work(x) > {r.randrange(18, 40)}", lambda: f"x > top and {self.num(v, 0)} % 2 == 0",
            lambda: f"({self.walrus(v)} := {value}) % 9 == 4 and x > top", lambda: f"x > top and ({self.walrus(v, False)} := work(x)) >= 0"])()
    def walrus(self, v, sure=True):
        w = self.r.choice(INTS); self.used.add(w)
        if sure: v["ints"].append(w)
        return w
    def assign(self, v, sure=True):
        """sets one variable; `sure`: in every round, so that later statements may read it"""
        r = self.r; c = r.randrange(12)
        if c < 5:
            w = r.choice(INTS); s = f"{w} = {self.num(v)}"; self.used.add(w)
            if sure: v["ints"].append(w)
            return [s]
        if c == 5: self.used.add("f"); return [f"f = {self.num(v, 1)} * 0.5"]
        if c == 6: self.used.add("s"); return [r.choice([f"s = text({self.num(v, 0)})", f"s = str({self.num(v, 1)})"])]
        if c == 7: self.used.add("l"); return [r.choice([f"l = [{self.num(v, 1)}, {self.num(v, 0)}]", f"l = [work(q) for q in range(x % 4)]"])]
        if c == 8: self.used.add("t"); return [f"t = ({self.num(v, 1)}, text(x))"]
        if c == 9: self.used.add("p"); return [f"p = Box({self.num(v, 1)})"] + ([f"p.items.append({self.num(v, 0)})"] if r.random() < .4 else [])
        if c == 10: return [r.choice([f"g1 = {self.num(v, 1)}", f"g2 = text({self.num(v, 0)})", f"g3 = [{self.num(v, 1)}]", f"g1 += {self.num(v, 1)}", f"g1 += {self.num(v, 0)}"])]
        return [r.choice([f"box.v = {self.num(v, 1)}", f"box.v += {self.num(v, 0)}", f"box.name = text(x)", f"box.items.append({self.num(v, 0)})", f"x = {self.num(v, 1)}"])]
    def leave(self, v):
        r = self.r; c = r.randrange(10); pre = sum([self.assign(v, False) for _ in range(r.choice([0, 0, 1, 2]))], [])
        if c < 6 or not self.free: return pre + ["break"]
        if c < 8: return pre + [r.choice([f"return f\"left with {{x}} {{{self.num(v, 0)}}}\"", "return state()"])]
        return pre + [r.choice([f"raise ValueError(f\"at {{x}} {{{self.num(v, 0)}}}\")", "a = 5 // (x - x)", "a = [1, 2][x + 2]"])]
    def stmt(self, v, d):
        r = self.r; c = r.randrange(20)
        if c < 8: return self.assign(v)
        if c < 10: return [f"if {self.num(v, 1)} % {r.randrange(2, 4)} == 0:"] + I(self.assign(dict(v, ints=list(v["ints"])), False)) + (["else:"] + I(self.assign(dict(v, ints=list(v["ints"])), False)) if r.random() < .4 else [])
        if c < 14: c = self.cond(v); return [f"if {c}:"] + I(self.leave(dict(v, ints=list(v["ints"]))))
        if c == 14: return [f"total += {self.num(v, 1)}"]
        if c == 15: return [r.choice([f"log.append(str({self.num(v, 1)}))", f"out.append({self.num(v, 1)})"])]
        if c == 16: return [f"if {self.num(v, 1)} % 5 == 0: continue"]
        if c == 17 and d:
            j = self.new("j"); self.used.add(j); w = dict(v, ints=v["ints"] + [j]); b = self.assign(w, False) + ([f"if {self.num(w, 1)} % 4 == 1: break"] if r.random() < .5 else [])
            return [f"for {j} in range({r.choice(['3', 'x % 3', '2'])}):"] + I(b) + (["else:"] + I(self.leave(dict(v)) if r.random() < .3 else self.assign(dict(v, ints=list(v["ints"])), False)) if r.random() < .3 else [])
        if c == 18 and d:
            w = r.choice(INTS); self.used.add(w); v["ints"].append(w)
            return [f"{w} = {self.num(v, 1)} % 30", f"while {w} > 1: {w} = {w} // 2 if {w} % 2 == 0 else {w} - 1"]
        return self.assign(v)
    def fun(self, k, module=False):
        r = self.r; self.used = set(); self.free = r.random() < .7 and not module; start = []; v = dict(ints=["x"])
        head = r.choice(["for x in range(n):"] * 3 + ["for x in xs:", "for i, x in enumerate(xs):", "for x, y in zip(xs, ys):"])
        if "i, x" in head: v["ints"].append("i"); self.used.add("i")
        if "x, y" in head: v["ints"].append("y"); self.used.add("y")
        body = sum([self.stmt(v, 1) for _ in range(r.randrange(2, 7))], [])
        ends = I(r.choice([["log.append('done')"], self.assign(dict(ints=["n"], x=0), False), ["total += 1000"]])) if r.random() < .3 and n_free(body) else []
        # before the loop: some have a value, the others may stay without one
        value = dict(a="-1", b="-2", c="-3", d="-4", f="-0.5", s="'before'", l="[-1]", t="(-1, 'none')", p="Box(-1)")
        for u in INTS + OTHER:
            if u in self.used and (r.random() < .5 or module or re.search(rf"\b{u} = ", "\n".join(ends))): start.append(f"{u} = {value[u]}")
        self.used.add("x")
        loop = [head] + I(body)
        if ends: loop += ["else:"] + ends
        how = r.random()
        if self.free and how < .15: loop = ["try:"] + I(loop) + ["except (ValueError, ZeroDivisionError, IndexError) as e: log.append(type(e).__name__)"]
        elif self.free and how < .25: loop = ["try:"] + I(loop) + ["finally: log.append(state())"]
        read = []
        text = "\n".join(start + loop)
        for u in sorted(u for u in self.used if re.search(rf"\b{u} :?= |\bfor [^:]*\b{u}\b[^:]* in ", text)): read += [f"try: r.append(f'{u}={{{u + '.show()' if u == 'p' else u}}}')", f"except NameError: r.append('{u}?')"]
        loop = start + loop
        if r.random() < .25:        # the next round of a loop around it looks at what this one has left
            loop = (start if module else []) + ["for again in range(3):"] + I(["r = []"] + read + ["out.append(len(str(r)))"] + loop + [r.choice(["top += 1", "if x % 2: break", "if x == 3: continue"]), "total += x"])
        first = ["xs = [q * 3 % 50 for q in range(n)]", "ys = [q + 1 for q in xs]", "total = 0", "out: list[int] = []", "r: list[str] = []"]; end = ["r = []"] + read
        if not module: return [f"def f{k}(n: int, top: int) -> str:"] + I(["global g1, g2, g3"] + first + loop + end + ["return f'{total} {out} {r}'"])
        # variables of a module; a function uses some of them, too
        names = sorted(self.used | {"total", "out", "xs", "ys", "r", "again", "j"}, key=len, reverse=True); some = [u for u in ("x", "a", "b", "total") if re.search(rf"\b{u} [:+]?= |\bfor [^:]*\b{u}\b[^:]* in ", "\n".join(first + loop))]
        text = re.sub(r"(?<![\w.'])(" + "|".join(names) + r")\b(?![\w'(=?])", rf"m{k}\1", "\n".join(I(first + loop + end + [f"print(k, n, top, total, out, r, look{k}())"])))
        looks = [f"def look{k}() -> str:"] + I(["t = ''"] + sum([[f"try: t += str(m{k}{u}) + ' '", "except NameError: t += '? '"] for u in some], []) + ["return t"])
        return looks + [f"for k, n, top in [({k}, 40, 20), ({k}, 40, 90), ({k}, 30, 28), ({k}, 30, 27)]:", "    reset()"] + text.split("\n") + ["    print(state())"]
def n_free(body): return not any("return" in x or "raise" in x for x in body)

def program(seed, funs=10):
    r = random.Random(seed); m = Make(r); L = [HEAD]
    for k in range(funs): L += m.fun(k)
    L += ["def run(k: int, n: int, top: int) -> str:"] + I([f"if k == {k}: return f{k}(n, top)" for k in range(funs)] + ["return ''"])
    L += [f"for k in range({funs}):", "    for n, top in [(40, 20), (40, 90), (70, 3), (30, 28), (30, 27), (6, 2), (64, 47)]:", "        reset()", "        try: print(k, n, top, run(k, n, top))",
          "        except (ValueError, ZeroDivisionError, IndexError, NameError) as e: print(k, n, top, type(e).__name__)", "        print(state())"]
    for k in range(funs, funs + 2): L += m.fun(k, True)
    return "\n".join(L) + "\n"

def main():
    a = sys.argv[1:]; jobs, keep, shares = 4, None, "1,2,3,16"
    if "-j" in a: i = a.index("-j"); jobs = int(a[i + 1]); del a[i:i + 2]
    if "--share" in a: i = a.index("--share"); shares = a[i + 1]; del a[i:i + 2]
    if "--keep" in a: i = a.index("--keep"); keep = Path(a[i + 1]); del a[i:i + 2]; keep.mkdir(parents=True, exist_ok=True)
    if len(a) < 3: sys.exit(__doc__)
    cypra, first, count = str(Path(a[0]).resolve()), int(a[1]), int(a[2]); bad = dead = refused = loops = funs = 0
    with tempfile.TemporaryDirectory(prefix="rcor", ignore_cleanup_errors=True) as d:
        def run(cmd, limit, **more):
            env = dict(os.environ, PYTHONUTF8="1", CYPRA_CACHE=str(Path(d) / "cache"), **more)
            try: p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=limit, env=env, stdin=subprocess.DEVNULL); return p.returncode, p.stdout, p.stderr
            except subprocess.TimeoutExpired: return -99, "", "does not end"
        def one(seed):
            t = program(seed); f = Path(d) / f"p{seed}"; f.with_suffix(".py").write_text(t, encoding="utf-8"); f.with_suffix(".cyp").write_text(t, encoding="utf-8")
            want = run([sys.executable, str(f.with_suffix(".py"))], 60)
            if want[0]: return seed, t, "cpython", want[2][-300:], 0, 0
            exe = str(f) + ".exe"; b = run([cypra, "build", "--cores", "--explain", str(f.with_suffix(".cyp")), "-o", exe], 900)
            if b[0]: return seed, t, "refused", (b[1] + b[2])[-600:], 0, 0
            shared = len(set(re.findall(r":(\d+): all cores", b[1] + b[2]))); w = want[1].splitlines(); wrong = {}
            for s in shares.split(","):
                for stress in ({}, {"CY_GC_STRESS": "4096"}):
                    got = run([exe], 120, CY_SHARE=s, **stress); g = got[1].splitlines()
                    if got[0] and not wrong: wrong[-1] = f"share {s} {stress}: exit {got[0]} {got[2][-200:]}"
                    for i in range(max(len(w), len(g))):
                        if w[i:i + 1] != g[i:i + 1] and i // 14 not in wrong: wrong[i // 14] = f"share {s} {stress} line {i + 1}\n  python {str(w[i:i + 1])[:420]}\n  here   {str(g[i:i + 1])[:420]}"
            os.unlink(exe)
            return seed, t, "differs" if wrong else "", "\n".join(wrong.values())[:1500], shared, len([k for k in wrong if k >= 0])
        with cf.ThreadPoolExecutor(jobs) as pool:
            for seed, t, what, text, shared, k in pool.map(one, range(first, first + count)):
                loops += shared; funs += k; bad += what == "differs"; refused += what == "refused"; dead += what == "cpython"
                if what:
                    print(f"{seed} {what}: {text}", flush=True)
                    if keep: (keep / f"p{seed}.cyp").write_text(t, encoding="utf-8")
    print(f"{count} programs with {loops} shared loops, {bad} differ (in {funs} functions), {refused} refused, {dead} that CPython does not run"); sys.exit(bad > 0)
if __name__ == "__main__": main()
