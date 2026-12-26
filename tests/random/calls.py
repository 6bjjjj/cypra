"""Calls: how arguments get to parameters. Functions, methods, static methods, constructors, dataclasses, closures and decorated functions with all kinds of parameters are called with
values, names, `*list`, `*tuple`, `*[...]`, `*range`, several stars, `**{...}` in every order; lists that are too short or too long raise the TypeError that CPython raises."""
import inspect
from engine import Gen
HEAD = """from __future__ import annotations
from dataclasses import dataclass
log: list[str] = []
def v(k: str, n: int) -> int:
    log.append(k)
    return n
def l(k: str, n: int) -> list[int]:
    log.append(k)
    return [n + i for i in range(n)]
def gen(n: int):
    for i in range(n): yield i * 3
keep: list[list[int]] = []
"""
def program(seed):
    g = Gen(seed, {}); r = g.r; g.w(HEAD); sigs = []; flo = [False]
    def params(method):
        need = [f"a{i}" for i in range(r.randrange(0, 4))]; opt = [f"b{i}" for i in range(r.randrange(0, 3))]; star = r.random() < .5; only = [f"c{i}" for i in range(r.randrange(0, 3))] if star or r.random() < .3 else []; slash = not star and need and r.random() < .1
        typed = r.random() < .7; flo[0] = typed and method == "def" and r.random() < .3; t = lambda: ": float" if flo[0] else ": int" if typed or r.random() < .4 else ""
        d = {x: r.choice([str(r.randrange(10, 99)), "None" if False else "-1", "BASE", "v('dflt', 5)" if False else "7"]) for x in opt + only if x in opt or r.random() < .5}
        one = lambda x: x + t() + (f" = {d[x]}" if ":" in "" else f"={d[x]}") if x in d else x + t()
        ps = [one(x) for x in need] + (["/"] if slash else []) + [one(x) for x in opt] + (["*rest: float" if flo[0] else r.choice(["*rest", "*rest: int"])] if star else ["*"] if only else []) + [one(x) for x in only]
        return need, opt, star, only, slash, d, ps
    def show(names, star):
        if flo[0]: return "f\"" + " ".join([f"{{{x} * 1.0}}" for x in names] + (["{len(rest)} {sum(rest) * 1.0} {[q + 1.0 for q in rest]}"] if star else [])) + "\"" # a whole number in a float prints with .0 here
        return "f\"" + " ".join([f"{{{x}}}" for x in names] + (["{len(rest)} {sum(rest)} {[q + 1 for q in rest]}"] if star else [])) + "\""
    g.w("BASE = 33")
    for k in range(9):
        form = r.choice(["def", "def", "def", "method", "method", "static", "class", "data", "closure", "deco", "klass", "keeps"]); need, opt, star, only, slash, d, ps = params(form); names = need + opt + only; n = f"f{k}"
        if form == "data":
            star, only, slash = False, [], False; g.w(f"@dataclass\nclass D{k}:"); [g.w(f"    {x}: int") for x in need]; [g.w(f"    {x}: int = {d[x]}") for x in opt]; g.w("    z: int = 4"); opt = opt + ["z"]; d["z"] = "4"; how = f"D{k}"
        elif form == "class":
            g.w(f"class K{k}:\n    def __init__({', '.join(['self'] + ps)}): self.s = {show(names, star)}\n    def __repr__(self) -> str: return self.s"); how = f"K{k}"
        elif form in ("method", "static", "klass"):
            first = {"method": ["self"], "static": [], "klass": ["cls"]}[form]; deco = {"method": "", "static": "    @staticmethod\n", "klass": "    @classmethod\n"}[form]
            g.w(f"class K{k}:\n    n = 5\n{deco}    def f({', '.join(first + ps)}) -> str:\n        log.append('run')\n        return {show(names, star)}\n    def me(self) -> K{k}:\n        log.append('me')\n        return self"); how = r.choice([f"K{k}().f", f"K{k}().me().f"]) if form == "method" else f"K{k}.f"
        elif form == "keeps" and star: g.w(f"def {n}({', '.join(ps)}):\n    keep.append(list(rest))\n    for q in rest:\n        if len(xs) < 9: xs.append(q)\n    return {show(names, star)}"); how = n
        elif form == "closure": g.w(f"def make{k}(w: int):\n    def f({', '.join(ps)}) -> str: return {show(names, star)} + str(w)\n    return f\ng{k} = make{k}(3)"); how = f"g{k}"
        elif form == "deco" and not star: g.w(f"def deco{k}(f):\n    def inner(*args, **kwargs): return 'deco ' + f(*args, **kwargs)\n    return inner\n@deco{k}\ndef {n}({', '.join(ps)}) -> str: return {show(names, star)}"); how = n
        else: g.w(f"def {n}({', '.join(ps)}) -> str:\n    log.append('run')\n    return {show(names, star)}"); how = n
        P = inspect.Parameter; kind = lambda i, x: P.POSITIONAL_ONLY if slash and x in need else P.POSITIONAL_OR_KEYWORD
        s = [P(x, kind(0, x), default=1 if x in d else P.empty) for x in need + opt] + ([P("rest", P.VAR_POSITIONAL)] if star else []) + [P(x, P.KEYWORD_ONLY, default=1 if x in d else P.empty) for x in only]
        sigs.append((how, inspect.Signature(s), need, opt, star, only, d, slash, form))
    g.w("xs = [1, 2]\nys: list[int] = []\nlong = [4, 5, 6, 7, 8]")
    m = [0]
    def mark(): m[0] += 1; return f"m{m[0]}"
    def val(): return r.choice([str(r.randrange(20)), f"v('{mark()}', {r.randrange(9)})", f"v('{mark()}', {r.randrange(9)})", "len(xs)", "n"])
    def call():
        how, sig, need, opt, star, only, d, slash, form = r.choice(sigs)
        for _ in range(40):
            pos, shape = [], []
            for _ in range(r.randrange(0, len(need) + len(opt) + 2)):
                x = r.random()
                if x < .55: pos.append(val()); shape.append(1)
                elif x < .7 and form != "deco": pos.append(r.choice(["*xs", "*ys", "*long", "*xs[:1]", f"*l('{mark()}', n)", "*[q for q in xs if q > 1]", "*range(n)", "*gen(n)", "*reversed(xs)", "*sorted(long)[:n]", "*(xs if n else ys)", "*{3: 1}", "*xs[n:]"])); shape.append(None)
                elif x < .85: e = [val() for _ in range(r.randrange(0, 3))]; pos.append("*[" + ", ".join(e) + "]"); shape.append(len(e))
                else: e = [val() for _ in range(r.randrange(1, 4))]; pos.append(r.choice(["*(" + ", ".join(e) + ",)", "*pair(" + ", ".join(e + e)[:0] + f"'{mark()}')"]) ); shape.append(len(e) if "pair" not in pos[-1] else 2)
            named = [x for x in need + opt + only if r.random() < (.3 if x in need + opt else .7)]
            good = False
            for n in range(9):
                count = sum(n if k is None else k for k in shape)
                try: sig.bind(*[0] * count, **{x: 0 for x in named}); good = True; break
                except TypeError: pass
                if None not in shape: break
            if good: break
        else: return "0"
        r.shuffle(named); kw = [f"{x}={val()}" for x in named]
        if len(kw) > 1 and r.random() < .3: x = kw.pop(); a, b = x.split("=", 1); kw.append(f'**{{"{a}": {b}}}')
        if kw and pos and pos[-1].startswith("*") and r.random() < .2: pos, kw = pos[:-1] + [kw[0], pos[-1]], kw[1:]
        return f"{how}({', '.join(pos + kw)})"
    g.w("def pair(k: str) -> tuple[int, int]:\n    log.append(k)\n    return (70, 80)")
    for c in range(6):
        g.w(f"def case{c}(n: int):"); g.ind = 1
        for _ in range(9): e = call(); g.label += 1; g.w(f"try: print('#{g.label}', {e}, log)"); g.w(f"except TypeError as e: print('#{g.label}', e, log)"); g.w("log.clear()")
        if g.chance(.5): g.w(f"print(max(*xs, n), min(n, *long), max(*[n, 3]), max(1, *ys, 2))"); g.w("print(*xs, n, *[1, 2], sep='-')")
        g.w("print(xs, ys, long, keep)\ndel xs[2:]"); g.ind = 0
        for q in r.sample(range(7), 3): g.w(f"case{c}({q})")
    return g.text()
