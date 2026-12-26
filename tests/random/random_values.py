"""random_values.py FIRST COUNT -b CYPRA -d STD [-k] [-s] [-v SEED] [-j N]
Random programs about small classes, run (a) as they are, (b) with CYPRA_VALUES=off (every class stays an object), (c) under CPython. All three
have to print the same. After every statement a program prints a number made of its whole state, so the first different line names the statement.
 -k: keep going after a difference   -s: (a) also with CY_GC_STRESS=4096   -v SEED: only write this program, with the state in full   -j: at a time"""
import os, random, subprocess, sys
from concurrent.futures import ThreadPoolExecutor

HEAD = '''from dataclasses import dataclass
from enum import Enum
import copy
class Color(Enum):
    RED = 1
    GREEN = 2
    BLUE = 3
COLORS = [Color.RED, Color.GREEN, Color.BLUE]
def fold(s: str) -> int:
    h = 7
    for c in s: h = (h * 31 + ord(c)) % 1000000007
    return h
def words(n: int) -> str:
    if n % 5 == 0: return ""
    if n % 5 == 1: return f"w{n}"
    if n % 5 == 2: return "fifteen  bytes!"
    return f"a longer text with the number {n}"
class Box[T]:
    def __init__(self, v: T, n: int):
        self.v = v
        self.n = n
    def get(self) -> T: return self.v
    def more(self) -> "Box[T]": return Box(self.v, self.n + 1)
'''
KINDS = ["int", "int", "int", "float", "float", "bool", "str", "str", "color", "class", "class", "opt", "pair", "list", "tupc"]

class Cls:
    def __init__(c, g, i):
        r = g.r; c.i = i; c.n = f"C{i}"; c.fields = []
        small = r.random() < 0.8
        for k in range(r.randrange(1, 4 if small else 7)):
            kind = r.choice(KINDS); sub = None
            if kind == "list" and r.random() < 0.6: kind = "int"
            if kind in ("class", "opt", "tupc"):
                if i == 0 or r.random() < 0.25: kind, sub = ("opt", i) if r.random() < 0.25 else ("str", None)
                else: sub = r.randrange(i)
            c.fields.append((f"f{k}", kind, sub))
        if not any(k in ("int", "float") for _, k, _ in c.fields): c.fields.insert(0, ("f9", "int", None))
        c.style = r.choice(["init", "init", "init", "data", "data", "frozen"])
        c.mut = c.style != "frozen" and r.random() < 0.35
        c.how = r.sample(["method", "outside", "aug", "nested", "loopvar", "holder", "swap", "for", "list", "dict", "own"], r.choice([1, 1, 2, 4])) if c.mut else []
        c.eq = "all" if c.style != "init" else r.choice(["none", "none", "all", "all", "first", "all"])
        c.hash = c.style == "frozen" or (c.style == "init" and c.eq in ("all", "first") and r.random() < 0.5 and all(k in ("int", "str", "bool") for _, k, _ in c.fields))
        if c.style == "frozen" and not all(k in ("int", "str", "bool") or (k == "class" and g.cls[s].hash) for _, k, s in c.fields): c.hash = False; c.style = "data"
        c.lt = r.random() < 0.3; c.repr = c.style != "init" or r.random() < 0.7
        c.handout = c.style == "init" and r.random() < 0.08; c.late = c.style != "frozen" and r.random() < 0.12; c.identity = r.random() < 0.15
        c.hazard = r.random() < 0.6; c.climbs = r.random() < 0.12
        c.extra = {x for x in ("add", "len", "call", "prop", "static") if r.random() < 0.35}
        c.num0, c.kind0 = next((f, k) for f, k, _ in c.fields if k in ("int", "float"))
        if c.kind0 == "float": c.how = ["loopvar" if h == "for" else h for h in c.how]
    def ann(c, kind, sub):
        q = '"' if sub == c.i else ""
        return {"int": "int", "float": "float", "bool": "bool", "str": "str", "color": "Color", "pair": "tuple[int, str]", "list": "list[int]"}.get(kind) or (f"tuple[C{sub}, int]" if kind == "tupc" else "") or q + (f"C{sub}" if kind == "class" else f"C{sub} | None") + q

class G:
    def __init__(g, seed, full=False):
        g.r = random.Random(seed); g.out = []; g.ind = 0; g.full = full; g.step = 0; g.tmp = 0; g.cls = []
        for i in range(g.r.randrange(2, 5)): g.cls.append(Cls(g, i))
    def w(g, s): g.out.append("    " * g.ind + s)
    def value(g, kind, sub, n):
        return {"int": f"{n} % 50 - 7", "float": f"({n} % 9) * 0.5", "bool": f"{n} % 3 == 1", "str": f"words({n})", "color": f"COLORS[{n} % 3]", "pair": f"({n} % 4, words({n} + 1))", "list": f"[{n} % 6, 1]"}.get(kind) \
            or (f"(make{sub}({n} // 2), {n} % 5)" if kind == "tupc" else f"make{sub}({n} // 2 + 1)" if kind == "class" else f"(make{sub}({n} // 3) if {n} % 4 == 1 and {n} > 1 else None)")
    def text(g, f, kind, sub):
        return {"int": f"str(self.{f})", "float": f"str(self.{f})", "bool": f"str(self.{f})", "str": f"self.{f}", "color": f"self.{f}.name", "pair": f"str(self.{f}[0]) + self.{f}[1]", "list": f"str(self.{f})", "class": f"self.{f}.text()", "tupc": f"self.{f}[0].text() + str(self.{f}[1])"}.get(kind) or f"opt{sub}(self.{f})"

    def klass(g, c):
        r = g.r; n = c.n; w = g.w; i = c.i
        if c.handout: w(f'REG{i}: list["{n}"] = []')
        if c.style != "init": w("@dataclass" + ("(frozen=True)" if c.style == "frozen" else ""))
        w(f"class {n}:"); g.ind += 1
        if c.style == "init":
            w("def __init__(self, " + ", ".join(f"{f}: {c.ann(k, s)}" for f, k, s in c.fields) + "):"); g.ind += 1
            if r.random() < 0.2: w(f"if {c.num0} > 1000000: raise ValueError('too large')")
            for f, k, s in c.fields: w(f"self.{f} = {f}")
            if "own" in c.how: w(f"self.{c.num0} += 1")
            if c.handout: w(f"REG{i}.append(self)")
            g.ind -= 1
        else:
            for f, k, s in c.fields: w(f"{f}: {c.ann(k, s)}")
        if c.repr and c.style == "init": w(f"def __repr__(self) -> str: return '{n}<' + self.text() + '>'")
        if c.style == "init":
            same = " and ".join(f"self.{f} == o.{f}" for f, k, s in c.fields)
            if c.eq == "all": w(f'def __eq__(self, o: "{n}") -> bool: return ' + same)
            if c.eq == "first": w(f'def __eq__(self, o: "{n}") -> bool: return self.{c.num0} == o.{c.num0}')
            if c.eq == "never": w(f'def __eq__(self, o: "{n}") -> bool: return False')
            if c.hash: w(f"def __hash__(self) -> int: return hash(self.{c.num0})")
        if c.lt: w(f'def __lt__(self, o: "{n}") -> bool: return self.{c.num0} < o.{c.num0}')
        w("def text(self) -> str: return " + ' + "|" + '.join(g.text(*f) for f in c.fields))
        w(f"def num(self) -> int: return int(self.{c.num0} * 2) + {r.randrange(9)}")
        args = ", ".join((f"self.{f} + n" if k == "int" else f"self.{f} + n * 0.5" if k == "float" and f == c.num0 else f"self.{f}") for f, k, s in c.fields)
        w(f'def moved(self, n: int) -> "{n}": return {n}({args})')
        mix = ", ".join(f"{'self' if r.random() < .5 else 'o'}.{f}" for f, k, s in c.fields)
        w(f'def mix(self, o: "{n}") -> "{n}": return {n}({mix})')
        w(f'def maybe(self, n: int) -> "{n} | None": return self if n % 3 == 0 else None if n % 3 == 1 else self.moved(n)')
        w(f'def me(self) -> "{n}": return self')
        for f, k, s in c.fields:
            if k == "class": w(f"def get_{f}(self) -> C{s}: return self.{f}")
        if c.hazard: # the place where the object is gets another one while its method runs
            w(f'def replace(self, xs: list["{n}"], i: int) -> str:'); w(f"    if i < len(xs): xs[i] = make{i}(self.num() + 11)"); w("    return self.text()")
            w(f'def grow(self, xs: list["{n}"]) -> str:'); w(f"    for i in range({r.choice([1, 9, 40])}): xs.append(make{i}(i))"); w("    s = self.text()"); w("    if len(xs) > 60: del xs[5:]"); w("    return s + self.text()")
            w(f'def empty(self, xs: list["{n}"]) -> str:'); w("    xs.clear()"); w(f"    for i in range(3): xs.append(make{i}(i + 20))"); w("    return self.text()")
            w(f'def fill(self, d: dict[str, "{n}"]) -> str:'); w(f"    for i in range({r.choice([2, 30])}): d[f'k{{i}}'] = make{i}(i)"); w(f"    d['a'] = make{i}(9)"); w("    return self.text()")
            w(f'def leave(self, h: "Hold{i}") -> str:'); w(f"    h.p = make{i}(self.num() + 5)"); w("    h.q = h.p"); w("    return self.text()")
            w("def globe(self) -> str:"); w(f"    global g{i}"); w(f"    g{i} = make{i}(self.num() + 3)"); w("    return self.text()")
            w("def after(self, f) -> str:"); w("    f()"); w("    return self.text()")
            w(f"def walk(self, xs: list[\"{n}\"], n: int):"); w("    for k in range(n):"); w("        yield self.num() + k"); w(f"        if xs: xs[0] = make{i}(k)"); w("    yield self.num()")
        if "add" in c.extra: w(f'def __add__(self, o: "{n}") -> "{n}": return self.mix(o).moved(1)')
        if "len" in c.extra: w("def __len__(self) -> int: return abs(self.num()) % 3")
        if "call" in c.extra: w("def __call__(self, n: int) -> int: return self.num() + n")
        if "prop" in c.extra: w("@property"); w("def twice(self) -> int: return self.num() * 2")
        if "static" in c.extra: w("@staticmethod"); w(f'def new(n: int) -> "{n}": return make{i}(n + 2)')
        if c.climbs: w("def climb(self, n: int) -> str:"); w("    while n > 0:"); w("        self = self.moved(1)"); w("        n -= 1"); w("    return self.text()")
        if "method" in c.how: w(f"def set(self, n: int): self.{c.num0} = n" + (" * 0.5" if c.kind0 == "float" else ""))
        g.ind -= 1
        w(f"def make{i}(n: int) -> {n}: return {n}(" + ", ".join(g.value(k, s, "n" if j == 0 else f"(n + {j})") for j, (f, k, s) in enumerate(c.fields)) + ")")
        w(f'def opt{i}(p: {n} | None) -> str: return "-" if p is None else p.text()')
    def tools(g, c):
        w = g.w; n = c.n; i = c.i; r = g.r
        w(f"class Hold{i}:"); w(f"    def __init__(self, p: {n}, q: {n} | None):"); w("        self.p = p"); w("        self.q = q"); w("        self.log = [p]")
        w(f"    def text(self) -> str: return self.p.text() + opt{i}(self.q) + str(len(self.log)) + self.log[-1].text()")
        if c.hazard: w("    def inside(self) -> str: return self.p.leave(self) + self.p.text()")
        w(f"g{i} = make{i}({r.randrange(30)})")
        w(f"def all{i}(xs: list[{n}]) -> str: return str(len(xs)) + ';'.join([p.text() for p in xs[:12]])")
        w(f"def dict{i}(d: dict[str, {n}]) -> str: return ';'.join([k + v.text() for k, v in list(d.items())[:12]])")
        w(f"def find{i}(xs: list[{n}], n: int) -> {n} | None:"); w("    for p in xs:"); w("        if p.num() % 5 == n % 5: return p"); w("    return None")
        w(f"def gen{i}(p: {n}, n: int):"); w("    for k in range(n):"); w("        yield p"); w(f"        p = p.moved(k + 1)")
        # Cypra evaluates a default value at every call (SPEC, "Default values"): it must not be told by a side effect or by its identity
        d = f"g{i}" if any(x.handout for x in g.cls) or c.identity or c.eq == "none" or c.mut else f"make{i}({r.randrange(9)})"
        w(f"def deflt{i}(n: int, p: {n} = {d}) -> {n}: return p if n % 2 == 0 else p.moved(n)" if d[0] == "m" else f"def deflt{i}(n: int) -> {n}: return g{i} if n % 2 == 0 else g{i}.moved(n)")
        w(f"def later{i}(p: {n}):"); w("    def f() -> str: return p.text()"); w("    return f")
        w(f"def pair{i}(p: {n}, n: int, q: {n}) -> str: return p.text() + str(n) + q.text()")
        w(f"def change{i}(xs: list[{n}]) -> int:"); w(f"    if xs: xs[0] = make{i}(len(xs) + 40)"); w(f"    xs.append(make{i}(3))"); w("    return len(xs)")
        w(f"def key{i}(p: {n}, xs: list[{n}]) -> int:"); w(f"    if len(xs) < 20: xs.append(p)"); w(f"    xs[0] = make{i}(len(xs))"); w("    return p.num()")
        if "outside" in c.how: w(f"def poke{i}(p: {n}, n: int): p.{c.num0} = n" + (" * 0.5" if c.kind0 == "float" else ""))
        if "aug" in c.how: w(f"def bump{i}(p: {n}): p.{c.num0} += 3")

    def body(g, where):
        r = g.r; w = g.w; top = where == "top"
        w("k0 = 0")
        for c in g.cls:
            i, n = c.i, c.n
            for s in (f"a{i} = make{i}({r.randrange(40)})", f"b{i} = make{i}({r.randrange(40)})", f"xs{i} = [make{i}(q * {r.randrange(1, 7)}) for q in range({r.randrange(1, 7)})]", f"ys{i}: list[{n}] = [a{i}, b{i}, a{i}]", f"d{i}: dict[str, {n}] = {{'a': a{i}, 'x': xs{i}[0]}}",
                      f"o{i}: {n} | None = {r.choice(['None', f'a{i}'])}", f"h{i} = Hold{i}(a{i}, {r.choice(['None', f'b{i}'])})", f"t{i} = (a{i}, 5, b{i})", f"bx{i} = Box(a{i}, 1)", f"bs{i} = [Box(p, j) for j, p in enumerate(xs{i})]", f"f{i} = later{i}(a{i})"): w(s)
            if c.hash: w(f"s{i} = {{a{i}, b{i}}}"); w(f"dk{i} = {{a{i}: 1, b{i}: 2}}")
            if c.style == "init" and c.eq == "none": w(f"si{i} = {{a{i}, b{i}}}")
        g.state()
        for _ in range(r.randrange(18, 40)): g.stmt(r.choice(g.cls), 2, top); g.state()
    def states(g, c): # the text of everything that belongs to a class, as a function
        i, n = c.i, c.n
        ps = [f"a: {n}", f"b: {n}", f"xs: list[{n}]", f"ys: list[{n}]", f"d: dict[str, {n}]", f"o: {n} | None", f"h: Hold{i}", f"t: tuple[{n}, int, {n}]", f"bx: Box[{n}]", f"bs: list[Box[{n}]]", "f"]
        parts = ["a.text()", "b.text()", f"all{i}(xs)", f"all{i}(ys)", f"dict{i}(d)", f"opt{i}(o)", "h.text()", "t[0].text()", "t[2].text()", "bx.v.text() + str(bx.n)", "';'.join([q.get().text() + str(q.n) for q in bs])", f"g{i}.text()", "f()"]
        if c.hash: ps += [f"s: set[{n}]", f"dk: dict[{n}, int]"]; parts += ["str(sorted([p.text() for p in s]))", "str(sorted([p.text() + str(v) for p, v in dk.items()]))"]
        if c.handout: parts += [f"str(len(REG{i}))", f"all{i}(REG{i}[-3:])"]
        g.w(f"def state{i}({', '.join(ps)}) -> str:")
        g.w("    return '/'.join([" + ", ".join(parts) + "])")
    def state(g):
        t = " + '#' + ".join(f"state{c.i}(" + ", ".join(f"{v}{c.i}" for v in ["a", "b", "xs", "ys", "d", "o", "h", "t", "bx", "bs", "f"] + (["s", "dk"] if c.hash else [])) + ")" for c in g.cls); g.step += 1
        g.w(f"print({g.step}, k0, {t if g.full else f'fold({t})'})")
        for c in g.cls: g.w(f"if len(xs{c.i}) > 30: xs{c.i} = xs{c.i}[:8]")
    def p(g, c): # an expression of class c
        r = g.r; i = c.i; k = r.randrange(16)
        return [f"a{i}", f"b{i}", f"xs{i}[{r.randrange(9)} % len(xs{i})]", f"ys{i}[0]", f"h{i}.p", f"t{i}[0]", f"g{i}", f"make{i}({r.randrange(60)})", f"a{i}.moved({r.randrange(4)})", f"b{i}.mix(a{i})", f"deflt{i}({r.randrange(4)})", f"(a{i} if k0 % 2 else b{i})", f"d{i}['a']",
                f"xs{i}[-1].me()", f"list(gen{i}(a{i}, 3))[{r.randrange(3)}]", f"max(xs{i}, key=lambda p: p.num())"][k]
    def stmt(g, c, depth, top):
        r = g.r; w = g.w; i = c.i; k = r.randrange(62); P = lambda: g.p(c); a = r.choice([f"a{i}", f"b{i}"]); L = r.choice([f"xs{i}", f"xs{i}", f"ys{i}"])
        ix = f"{r.randrange(9)} % len({L})"; da = f"d{i}['a']"
        if k <= 3: w(f"{a} = {P()}")
        elif k <= 5: w(f"{L}[{ix}] = {P()}")
        elif k == 6: w(f"{L}.append({P()})")
        elif k == 7: w(f"i1, i2 = {ix}, {r.randrange(9)} % len({L})"); w(f"{L}[i1], {L}[i2] = {L}[i2], {L}[i1]")
        elif k == 8: w(f"d{i}['{r.choice('axyz')}'] = {P()}")
        elif k == 9: w(f"o{i} = " + r.choice([f"d{i}.get('{r.choice('axyz')}')", f"find{i}({L}, {r.randrange(5)})", f"{P()}.maybe({r.randrange(6)})", "None", f"h{i}.q"])); w(f"if o{i} is not None: {a} = o{i}")
        elif k == 10: w(f"h{i}.p = {P()}")
        elif k == 11: w(f"h{i}.q = {r.choice(['None', P(), f'h{i}.p'])}"); w(f"h{i}.log.append({P()})")
        elif k == 12: w(f"t{i} = ({P()}, k0, {P()})"); w(f"{a}, k0, _ = t{i}")
        elif k == 13: w(f"f{i} = later{i}({P()})")
        elif k == 14: # the loop variable is the old object, whatever the list gets
            w(f"for j, p in enumerate({L}):"); w(f"    {L}[j] = " + r.choice(["p.moved(1)", f"make{i}(j)", f"{L}[0]", f"p.mix({L}[-1])"])); w("    print(p.text(), end=' ')"); w("print()")
        elif k == 15: w(f"for p in {L}:"); w(f"    if len({L}) < 14: {L}.append(p.mix({a}))"); w("    k0 = (k0 + p.num()) % 1000"); w(f"    {a} = p")
        elif k == 16: w(f"for k, v in d{i}.items():"); w(f"    d{i}[k] = " + r.choice(["v.moved(2)", a, f"v.mix({a})"])); w("    print(k, v.text(), end=' ')"); w("print()")
        elif k == 17: w(f"for p in gen{i}({P()}, 4):"); w(f"    {L}[0] = p"); w("    k0 = (k0 + p.num()) % 1000")
        elif k == 18: w(f"{L} = " + r.choice([f"[p.moved(1) for p in {L}]", f"[p for p in {L} if p.num() % 2 == 0] + [{a}]", f"{L}[::-1]", f"[{P()}] * 3", f"sorted({L}, key=lambda p: (p.text(), p.num()))", f"{L}[1:] + {L}[:1]", f"list(gen{i}({a}, 3))", f"list(d{i}.values())"]))
        elif k == 19: w(f"{L}.sort(key=lambda p: " + r.choice(["p.num()", "(p.text(), p.num())", "(-p.num(), p.text())", "p.text()"]) + r.choice(["", ", reverse=True"]) + ")")
        elif k == 20 and c.lt: w(r.choice([f"{L}.sort()", f"{a} = min({L})", f"{a} = sorted({L})[-1]", f"print({a} < {P()})"]))
        elif k <= 23: # comparisons
            w("print(" + r.choice([f"{a} == {P()}", f"{a} != {P()}", f"{a} in {L}", f"{L} == ys{i}", f"{L}.count({a})", f"({L}.index({a}) if {a} in {L} else -1)", f"({a}, 1) == ({P()}, 1)", f"o{i} == {a}", f"d{i} == {{'a': {a}}}", f"[{a}] == [{a}]", f"{a} == {a}", f"h{i}.q == o{i}"]) + ")")
        elif k == 24 and c.eq != "none": w(f"if {a} in {L}: {L}.remove({a})"); w(f"if not {L}: {L}.append({P()})")
        elif k == 25 and c.hash: w(r.choice([f"s{i}.add({P()})", f"s{i}.discard({P()})", f"dk{i}[{P()}] = k0", f"print({P()} in s{i}, dk{i}.get({P()}, -1))", f"print(hash({a}) == hash({P()}) or {a} != {P()})", f"print(len(s{i} | {{{P()}}}))"]))
        elif k == 25 and c.style == "init" and c.eq == "none": w(r.choice([f"si{i}.add({P()})", f"print({P()} in si{i})", f"print(len(si{i}))"])); w(f"print(len(si{i}))")
        elif k == 26 and c.repr: w("print(" + r.choice([a, L, f"d{i}", f"({P()}, 1)", f"o{i}", f"[({a}, 2)]", f"str({a})", f"repr({L}[0])"]) + ")")
        elif k == 26: w(f"print({a}.text())")
        elif k in (27, 28) and c.hazard: w("print(" + r.choice([f"{L}[{ix}].replace({L}, {ix})", f"{L}[0].replace({L}, 0)", f"{L}[{ix}].grow({L})", f"{L}[{ix}].empty({L})", f"{da}.fill(d{i})", f"h{i}.p.leave(h{i})", f"h{i}.inside()", f"g{i}.globe()", f"{a}.replace({L}, 0)", f"{L}[-1].me().grow({L})", f"list({L}[0].walk({L}, 3))"]) + ")")
        elif k == 29 and c.hazard: # a closure gives the variable another object while a method of the old one runs
            g.tmp += 1; w(f"def cl{g.tmp}():"); w(f"    {'global' if top else 'nonlocal'} {a}"); w(f"    {a} = make{i}({r.randrange(30)})"); w(f"print({a}.after(cl{g.tmp}), {a}.text())")
        elif k == 30: w("print(" + r.choice([f"pair{i}({L}[0], change{i}({L}), {L}[0])", f"pair{i}({a}, change{i}({L}), {L}[-1])", f"[{L}[0], make{i}(change{i}({L})), {L}[0]][0].text()", f"{L}[0].mix(make{i}(change{i}({L}))).text()", f"({L}[0], change{i}({L}))[0].text()"]) + ")")
        elif k == 31:
            w("try:"); w(f"    {a} = {P()}"); w(f"    if {a}.num() % 2 == {r.randrange(2)}: raise ValueError('odd')"); w(f"    {a} = {a}.moved(1)"); w("except ValueError as err:"); w(f"    print(err, {a}.text())"); w(f"    {L}.append({a})")
        elif k == 32: w(f"if (w{i} := find{i}({L}, {r.randrange(5)})) is not None:"); w(f"    {L}[{ix}] = make{i}(2)"); w(f"    print(w{i}.text())")
        elif k == 33: w(f"{a} = copy.copy({P()})" if r.random() < 0.4 else f"{a} = {P()}")
        elif k == 34: w(f"d{i} = {{k: v.moved(1) for k, v in d{i}.items()}}"); w(f"{da} = {P()}")
        elif k == 35: w(f"p{i} = d{i}.pop('{r.choice('xyz')}', None)"); w(f"if p{i} is not None: print(p{i}.text())")
        elif k == 36: w(f"q{i} = {L}.pop({r.choice(['', '0'])})"); w(f"{L}.append({f'make{i}(4)'})"); w(f"print(q{i}.text())")
        elif k == 37: w(f"a{i}, b{i} = b{i}, a{i}")
        elif k == 38 and any(k == "class" for _, k, _ in c.fields):
            f, _, s = r.choice([x for x in c.fields if x[1] == "class"]); w(f"a{s} = " + r.choice([f"{a}.{f}", f"{a}.get_{f}()", f"{L}[0].{f}", f"h{i}.p.{f}"])); w(f"xs{s}.append(b{i}.{f})")
        elif k == 39: w(f"nested{i} = [{L}[:2], [{a}]]"); w(f"nested{i}[0][0] = {P()}"); w(f"nested{i}.append(nested{i}[0])"); w(f"nested{i}[2][-1] = {a}"); w(f"print([all{i}(q) for q in nested{i}])")
        elif k == 40: w(f"for _ in range(3): {a} = {a}.moved(1).mix({P()})")
        elif k == 41: w(f"for p, q in zip({L}, {L}[1:]): k0 = (k0 * 3 + p.mix(q).num()) % 1000"); w("k0 += 1")
        elif k == 42 and c.identity: w("print(" + r.choice([f"{a} is {P()}", f"{L}[0] is {L}[-1]", f"h{i}.p is not {a}", f"id({a}) == id(ys{i}[0])", f"t{i}[0] is {a}", f"o{i} is {a}", f"any([p is {a} for p in {L}])", f"{a}.me() is {a}"]) + ")")
        elif k == 43 and depth > 0: w(f"for z{depth} in range({r.choice([2, 3])}):"); g.ind += 1; g.stmt(c, depth - 1, top); g.ind -= 1
        elif k == 44 and depth > 0: w(f"if {a}.num() % 2 == {r.randrange(2)}:"); g.ind += 1; g.stmt(c, depth - 1, top); g.ind -= 1; w("else:"); g.ind += 1; g.stmt(r.choice(g.cls), depth - 1, top); g.ind -= 1
        elif k == 42 and c.climbs: w(f"print({P()}.climb(2), {a}.climb(3), {a}.text())")
        elif k == 42: w(f"print({a}.mix(({a} := {P()})).text())")
        elif k == 45: # a key function that changes another list, and one that sees the elements while they are read
            w(f"m{i} = " + r.choice([f"max({L}, key=lambda p: key{i}(p, ys{i}))" if L != f"ys{i}" else f"max({L}, key=lambda p: p.num())", f"sorted({L}[:], key=lambda p: key{i}(p, {L}))[0]", f"[p for p in {L}[:] if key{i}(p, {L}) % 2 == 0 or p.num() >= 0][0]"])); w(f"print(m{i}.text())")
        elif k == 46: w(r.choice([f"bx{i} = Box({P()}, k0)", f"bx{i} = bx{i}.more()", f"bs{i}.append(bx{i}.more())", f"bs{i}[0] = Box({P()}, 3)", f"{a} = bx{i}.get()", f"{a} = bs{i}[-1].v", f"bb = Box(bx{i}, 2)\n{'    ' * g.ind}bx{i} = bb.get().more()", f"bs{i} = [q.more() for q in bs{i}[:5]]", f"bx{i} = max(bs{i}, key=lambda q: q.n)"]))
        elif k == 47 and "add" in c.extra: w(r.choice([f"{a} += {P()}", f"{L}[{ix}] += {a}", f"h{i}.p += {a}", f"d{i}['a'] += {P()}", f"{a} = {a} + {P()} + {a}", f"{a} = sum({L}[1:], {L}[0])"]))
        elif k == 48 and "len" in c.extra and not os.environ.get("NO_TRUTH"): w(r.choice([f"print(len({P()}), bool({a}), not {a})", f"if o{i}: print('there', o{i}.text())", f"{a} = o{i} or {P()}", f"print([p.num() for p in {L} if p])", f"while {a}: {a} = {a}.moved(1) if {a}.num() % 7 else make{i}(0) if len(make{i}(0)) == 0 else {a}.moved(5)" if False else f"print(any({L}), all({L}))"]))
        elif k == 49 and "call" in c.extra: w(r.choice([f"print({P()}(3))", f"print(sum([p(1) for p in {L}]))", f"print({L}[0](change{i}({L})))"]))
        elif k == 50 and "prop" in c.extra: w(f"print({P()}.twice, {L}[0].twice)")
        elif k == 51 and "static" in c.extra: w(f"{a} = {n}.new({r.randrange(9)})" if (n := c.n) else "")
        elif k == 52: w(f"mt{i}, mn{i} = {L}[0].text, {a}.num"); w(f"{L}[0] = make{i}(6)"); w(f"{a} = {P()}"); w(f"print(mt{i}(), mn{i}())")
        elif k >= 53 and c.mut: g.mutate(c, a, L, ix, P)
        else: w(f"k0 = (k0 + {P()}.num()) % 1000")
    def mutate(g, c, a, L, ix, P):
        r = g.r; w = g.w; i = c.i; f = c.num0; n = r.randrange(100); h = r.choice(c.how); da = f"d{i}['a']"; m = f"{n}.5" if c.kind0 == "float" else str(n)
        if h == "method": w(f"{r.choice([a, f'{L}[{ix}]', f'h{i}.p', f'g{i}'])}.set({n})")
        elif h == "outside": w(f"poke{i}({r.choice([a, f'{L}[{ix}]', f'h{i}.p', f't{i}[0]'])}, {n})")
        elif h == "aug": w(f"bump{i}({r.choice([a, f'{L}[0]', da])})")
        elif h == "nested":
            out = [(x, y) for x in g.cls for y, k, s in x.fields if k == "class" and s == i]
            if out: x, y = r.choice(out); w(f"{r.choice([f'a{x.i}', f'xs{x.i}[0]', f'h{x.i}.p'])}.{y}.{f} = {m}")
            else: w(f"{a}.{f} = {m}")
        elif h == "loopvar": w(f"for p in {L}: p.{f} += 2")
        elif h == "holder": w(f"h{i}.p.{f} = {m}")
        elif h == "swap": w(f"{a}.{f}, {L}[0].{f} = {L}[0].{f}, {a}.{f}")
        elif h == "for": w(f"for {a}.{f} in range(3): pass")
        elif h == "list": w(f"{L}[{ix}].{f} -= 4")
        elif h == "dict": w(f"for k, v in d{i}.items(): v.{f} = {m}")
        else: w(f"{a} = {P()}")

    def program(g):
        r = g.r; g.out.append(HEAD)
        for c in g.cls: g.klass(c)
        for c in g.cls: g.tools(c)
        for c in g.cls: g.states(c)
        if r.random() < 0.65:
            g.w("def run(turn: int):"); g.ind = 1; g.body("function"); g.ind = 0
            g.w("for turn in range(3): run(turn)")
        else: g.body("top")
        for c in g.cls: # a subclass that turns up at the end
            if c.late:
                n = c.n; g.w(f"class Late{c.i}({n}):"); g.w("    def num(self) -> int: return 77"); g.w(f"    def moved(self, n: int) -> {n}: return self")
                g.w(f"zs{c.i}: list[{n}] = [make{c.i}(1), Late{c.i}(" + ", ".join(g.value(k, s, str(4 + j)) for j, (f, k, s) in enumerate(c.fields)) + ")]")
                g.w(f"for p in zs{c.i}: print(p.num(), p.moved(2).text(), isinstance(p, Late{c.i}))")
        return "\n".join(g.out) + "\n"

def run(cmd, env, t=90):
    try: r = subprocess.run(cmd, capture_output=True, text=True, timeout=t, env={**os.environ, **env}, errors="replace")
    except subprocess.TimeoutExpired: return "timeout", ""
    return r.returncode, r.stdout + ("" if r.returncode == 0 else "\n" + r.stderr[-1800:])
def where(want, got):
    x, y = want.split("\n"), got.split("\n"); at = next((i for i in range(min(len(x), len(y))) if x[i] != y[i]), min(len(x), len(y)))
    return f"line {at + 1}: want {x[at][:220] if at < len(x) else '<end>'!r}\n                got  {y[at][:220] if at < len(y) else '<end>'!r}"
if __name__ == "__main__":
    a = sys.argv[1:]; opt = lambda n, d: a[a.index(n) + 1] if n in a else d
    if "-v" in a: print(G(int(opt("-v", 0)), True).program()); sys.exit()
    first, count, cypra, std = int(a[0]), int(a[1]), opt("-b", "cypra"), opt("-d", ""); os.makedirs("vf", exist_ok=True)
    env = {"CYPRA_STD": std, "PYTHONIOENCODING": "utf-8", "NO_COLOR": "1"}
    def one(seed):
        p = f"vf/v{seed}.cyp"; open(p, "w", encoding="utf-8").write(G(seed).program())
        c0, want = run(["python3", p], env)
        if c0 != 0: return seed, "python", want[-400:]
        tries = [("as it is", {}, [] if seed % 4 == 0 else ["--fast"]), ("CYPRA_VALUES=off", {"CYPRA_VALUES": "off"}, ["--fast"])] + ([("stress", {"CY_GC_STRESS": "4096"}, [])] if "-s" in a else [])
        bad = []
        for name, e, o in tries:
            c1, got = run([cypra, "run", *o, p], {**env, **e})
            if c1 == "timeout": c1, got = run([cypra, "run", *o, p], {**env, **e}, 600)
            if c1 == "timeout": return seed, "undecided", name + ": no end within ten minutes"
            if c1 not in (0, "timeout") and not got.split("\n")[0].startswith("1 "): return seed, "rejected", name + ": " + got.strip()[-500:]
            if c1 != 0 or got != want: bad.append(f"{name}: exit {c1}, {where(want, got)}" + ("\n" + got.strip()[-500:] if c1 != 0 else ""))
        if bad: return seed, "DIFFERENT", "\n   ".join(bad)
        os.remove(p); return seed, "", ""
    n = {"": 0, "python": 0, "rejected": 0, "undecided": 0, "DIFFERENT": 0}
    with ThreadPoolExecutor(int(opt("-j", "2"))) as ex:
        for seed, kind, text in ex.map(one, range(first, first + count)):
            n[kind] += 1
            if kind == "python": print(f"python seed {seed}: {text.strip().splitlines()[-1]}", flush=True)
            elif kind: print(f"{kind} seed {seed}\n   {text}", flush=True)
            if kind == "DIFFERENT" and "-k" not in a: os._exit(1)
    print(f"{count} programs from {first}: {n['DIFFERENT']} different, {n['rejected']} rejected by Cypra, {n['undecided']} undecided, {n['python']} no Python program")
