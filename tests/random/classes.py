"""Classes: up to three levels of inheritance, super() with and without results, virtual methods that call one another, properties with setters, class attributes, static and class methods,
operators, comparisons, hashes, containers of objects, dataclasses, abstract methods, isinstance, fields that change their value through a base class."""
from engine import Gen
OPS = [("__add__", "+"), ("__sub__", "-"), ("__mul__", "*"), ("__mod__", "%"), ("__or__", "|"), ("__and__", "&"), ("__lshift__", "<<"), ("__floordiv__", "//")]
def program(seed):
    g = Gen(seed, {}); r = g.r; g.w("from dataclasses import dataclass, field\nfrom abc import ABC, abstractmethod")
    fams = []
    for f in range(3):
        base = f"B{f}"; levels = r.randrange(1, 4); cls = [(base, None)]
        for l in range(1, levels + 1): cls += [(f"{base}_{l}{x}", r.choice([n for n, p in cls])) for x in "ab"[:r.randrange(1, 3)]]
        meth = [f"m{i}" for i in range(r.randrange(2, 5))]; ops = r.sample(OPS, r.randrange(0, 4)); order = r.random() < .5; eq = r.random() < .6; hashes = eq and r.random() < .7; prop = r.random() < .6; count = r.random() < .5; abstract = r.random() < .3; has = {}
        info = dict(base=base, cls=cls, meth=meth, ops=ops, order=order, eq=eq, hash=hashes, prop=prop, count=count, abstract=abstract, fields={}, truth=r.random() < .3, length=r.random() < .4, call=r.random() < .3, item=r.random() < .4, iter=r.random() < .4, contains=r.random() < .3, rev=r.random() < .25)
        def value(n="n"): return r.choice([f"{n} + {r.randrange(9)}", f"{n} * {r.randrange(1, 4)}", "self.v", "self.w % 7", f"self.v + {n}", f"{r.randrange(20)}"])
        for name, parent in cls:
            up = f"({parent})" if parent else ("(ABC)" if abstract else ""); g.w(f"class {name}{up}:"); g.ind = 1; own = [f"f{len(info['fields'])}_{i}" for i in range(r.randrange(0, 3))] if parent else []; info["fields"][name] = own; start = len(g.out)
            if not parent or r.random() < .5: g.w(f"kind: str = '{name}'" if False else f"KIND = '{name}'") if not parent else None
            if count and not parent: g.w("made = 0")
            if not parent:
                g.w("def __init__(self, v: int, w: int = 3):"); g.w("    self.v = v"); g.w("    self.w = w"); g.w("    self.tag = 't' + str(v)")
                if count: g.w(f"    {name}.made += 1")
                if r.random() < .3: g.w(f"    self.w += self.{meth[0]}(1) % 5")
            elif own or r.random() < .4:
                g.w("def __init__(self, v: int, w: int = " + str(r.randrange(5)) + "):"); early = [x for x in own if r.random() < .5 or r.random() < .7]
                for x in own: g.w(f"    self.{x} = {r.choice(['v * 2', 'w + 1', str(r.randrange(9))])}")
                g.w(f"    super().__init__({r.choice(['v', 'v + 1', 'v * 2'])}, {r.choice(['w', 'w', 'w + 2'])})")
                if r.random() < .5: g.w(f"    self.tag += '{name[-1]}'")
            mine = [x for x in ([p for p in own] + ["v", "w"])]
            for i, m in enumerate(meth):
                if parent and r.random() < .55: continue
                if not parent and abstract and i == len(meth) - 1:
                    g.w("@abstractmethod"); g.w(f"def {m}(self, n: int) -> int: ..."); continue
                has.setdefault(m, set()).add(name); g.w(f"def {m}(self, n: int) -> int:"); g.ind += 1
                if r.random() < .3: g.w(f"self.{r.choice(mine)} += {r.choice(['n', '1', '2'])}")
                if r.random() < .25: g.w(f"if n > {r.randrange(2, 9)}: return {value()}")
                ups = parent and any(a in has[m] for a in chain(cls, parent)); s = value()
                if ups and r.random() < .7: s = f"super().{m}({r.choice(['n', 'n + 1', 'self.w'])}) + {r.randrange(4)}"
                elif i > 0 and r.random() < .5: s = f"self.{meth[r.randrange(i)]}(n % 5) + {s}"
                elif own and r.random() < .6: s = f"self.{r.choice(own)} * 2 + n"
                g.w(f"return ({s}) % 10007"); g.ind -= 1
            if not parent or r.random() < .3:
                g.w("def name(self) -> str:"); g.w(f"    return {r.choice([repr(name), 'self.tag', 'type(self).__name__', 'self.KIND'])}" + (f" + '<' + super().name()" if parent else ""))
            if not parent:
                a = r.choice(["self.v", "self.v % 5", "self.v + self.w"]); b = a.replace("self", "o"); info["key"] = a
                if eq: g.w(f'def __eq__(self, o) -> bool: return isinstance(o, {base}) and {a} == {b}')
                if hashes: g.w(f"def __hash__(self) -> int: return hash({a})")
                if order: g.w(f'def __lt__(self, o: "{base}") -> bool: return {a} < {b}')
                if order and r.random() < .3: g.w(f'def __le__(self, o: "{base}") -> bool: return {a} <= {b}')
                for n, o in ops: g.w(f'def {n}(self, o: "{base}") -> "{base}":'); g.w(f"    self.w = (self.w {r.choice(['+', '^', '*'])} o.v) % 101"); g.w("    return " + r.choice(["self", "o", "self if self.v > o.v else o"]))
                if info["rev"]: g.w("def __radd__(self, n: int) -> int: return n + self.v")
                if info["truth"]: g.w("def __bool__(self) -> bool: return self.w % 2 == 0")
                if info["length"]: g.w("def __len__(self) -> int: return self.v % 4")
                if info["call"]: g.w(f"def __call__(self, n: int) -> int: return self.{meth[0]}(n) + 1")
                if info["item"]: g.w("def __getitem__(self, i: int) -> int:"); g.w("    if i > 5: raise IndexError(i)"); g.w("    return self.v + i"); g.w("def __setitem__(self, i: int, x: int): self.w = i * 10 + x")
                if info["iter"]: g.w("def __iter__(self):"); g.w("    for i in range(self.v % 4): yield i * self.w")
                if info["contains"]: g.w("def __contains__(self, n: int) -> bool: return n == self.v or n == self.w")
                if prop: g.w("@property"); g.w("def size(self) -> int: return self.v * 2 + self.w"); g.w("@size.setter"); g.w("def size(self, n: int):"); g.w("    self.v = n // 2"); g.w("    self.w = n % 2")
                g.w("@staticmethod"); g.w("def twice(n: int) -> int: return n * 2"); g.w("@classmethod"); g.w("def new(cls, n: int): return cls(n, n + 1)" if not abstract else "def label(cls) -> str: return cls.KIND + '!'")
                g.w("def __repr__(self) -> str: return f'{self.name()}({self.v}, {self.w})'") if r.random() < .8 else g.w("def __str__(self) -> str: return 'S' + self.name() + str(self.w)")
            if len(g.out) == start: g.w("pass")
            g.ind = 0
        last = meth[-1]; info["real"] = [n for n, p in cls if not abstract or any(a in has.get(last, ()) for a in chain(cls, n))]; info["str"] = "str"
        if info["real"]: fams.append(info)
    ds = []
    for k in range(2):
        opts = r.sample(["order=True", "frozen=True", "eq=True"], r.randrange(0, 3)); frozen = "frozen=True" in opts; g.w("@dataclass" + (f"({', '.join(opts)})" if opts else "")); g.w(f"class D{k}:\n    a: int\n    b: str = 'x'\n    c: float = 0.5"); more = r.random() < .5
        if more: g.w("    d: list[int] = field(default_factory=list" + (", compare=False" if r.random() < .5 else "") + ")")
        if r.random() < .4 and not frozen: g.w("    def __post_init__(self): self.a += 1")
        g.w("    def total(self) -> float: return self.a + self.c")
        if r.random() < .5: g.w(f"@dataclass{'(frozen=True)' if frozen else ''}\nclass D{k}s(D{k}):\n    e: int = 4\n    def total(self) -> float: return super().total() + self.e"); ds.append((k, opts, more, True, frozen))
        else: ds.append((k, opts, more, False, frozen))
    g.w("def tell(x) -> str: return str(x)")
    for c, f in enumerate(fams * 2):
        b = f["base"]; real = f["real"]; g.w(f"def case{c}(n: int):"); g.ind = 1
        g.w("xs: list[" + b + "] = [" + ", ".join(f"{r.choice(real)}({r.choice(['n', str(r.randrange(12)), 'n + 1'])}{r.choice(['', ', 2', ', n'])})" for _ in range(4)) + "]"); g.w("p, q = xs[0], xs[1]"); g.note("[str(x) for x in xs]"); state = "[(x.v, x.w, x.tag) for x in xs]"
        g.safe = c % 2 == 1
        for _ in range(r.randrange(8, 18)):
            o = r.choice(["p", "q", "xs[2]", "xs[-1]", "xs[n % 4]"]); m = r.choice(f["meth"]); k = r.randrange(24)
            if k <= 3: g.do(f"n = {o}.{m}({r.choice(['n', '2', 'n % 7'])}) % 97"); g.note("n", state)
            elif k == 4: g.note(f"[x.{m}(1) for x in xs]", state)
            elif k == 5: g.do(f"{r.choice(['p', 'q', 'xs[1]'])} = {r.choice(real)}(n, {r.randrange(9)})"); g.note("str(p)", "q.name()")
            elif k == 6: g.note(*[f"isinstance({o}, {x})" for x, _ in f["cls"][:4]])
            elif k == 7 and f["ops"]: g.do(f"p = {o} {r.choice(f['ops'])[1]} q"); g.note("p.name()", state)
            elif k == 8 and f["ops"]: g.do(f"q {r.choice(f['ops'])[1]}= {o}"); g.note("q.name()", state)
            elif k == 9: g.note(f"{o} == q", f"{o} != p", "p in xs", "xs.index(q)" if f["eq"] else "xs[1] is q") if f["eq"] or True else None
            elif k == 10 and f["order"]: g.note("[x.v for x in sorted(xs)]", "p < q", "p > q", "max(xs).v", "min(xs).name()") ; g.do("xs.sort()"); g.note(state)
            elif k == 11 and f["hash"]: g.w("d = {}" if False else f"d = {{x: i for i, x in enumerate(xs)}}"); g.note("len(d)", "len({x for x in xs})", "d.get(p, -1)", "q in d", "sorted(d.values())")
            elif k == 12 and f["prop"]: g.w(f"{o}.size = {r.choice(['n', '9', 'n + 4'])}"); g.w(f"{o}.size += 3"); g.note(f"{o}.size", state)
            elif k == 13 and f["count"]: g.note(f"{b}.made"); g.w(f"{b}.made += 10")
            elif k == 14: g.note(f"{b}.twice(n)", f"{o}.twice(4)", f"{b}.KIND", f"{o}.KIND")
            elif k == 15 and not f["abstract"]: g.w(f"z{g.count} = {r.choice(real)}.new(n)"); g.note(f"z{g.count}.name()", f"z{g.count}.v", f"type(z{g.count}).__name__"); g.count += 1
            elif k == 16 and f["truth"] or k == 17 and f["length"]: g.note(f"bool({o})", "'yes' if p else 'no'", "not q", "len([x for x in xs if x])")
            elif k == 17 and f["call"]: g.note(f"{o}(n)")
            elif k == 18 and f["item"]: g.w(f"{o}[2] = n % 9"); g.note(f"{o}[1]", state)
            elif k == 19 and f["iter"]: g.note(f"list({o})", f"sum({o})", "[a for x in xs for a in x]")
            elif k == 20 and f["contains"]: g.note(f"n in {o}", f"p.v in p")
            elif k == 21 and f["rev"]: g.note(f"5 + p")
            elif k == 22:
                kids = [x for x, u in f["cls"] if x in real and f["fields"][x]]
                if kids: x = r.choice(kids); a = f["fields"][x][0]; g.w(f"for x in xs:"); g.w(f"    if isinstance(x, {x}):"); g.w(f"        x.{a} += n % 5"); g.ind += 2; g.note(f"x.{a}", "x.name()"); g.ind -= 2
            else: g.w(f"{o}.{r.choice(['v', 'w'])} {r.choice(['=', '+=', '='])} {r.choice(['n % 50', '4', 'len(xs)'])}"); g.note(state, f"f'{{{o}}}'", f"tell({o})")
        g.ind = 0
    for i, (k, opts, more, sub, frozen) in enumerate(ds):
        g.w(f"def data{i}(n: int):"); g.ind = 1; g.w(f"xs = [D{k}(n), D{k}({r.randrange(5)}, 'y'), D{k}(n, c=1.5), D{k}(b='k', a=2)]"); g.note("xs", "xs[0] == xs[2]", f"xs[0] == D{k}(n)", "[x.total() for x in xs]")
        if "order=True" in opts: g.note("sorted(xs)", "xs[0] < xs[1]", "max(xs)")
        if frozen: g.note("len({x: 1 for x in xs + xs})" if not more else "1"); g.w("try: setattr(xs[0], 'a', 5)" if False else "pass")
        else: g.w("xs[0].a += 5"); g.w("xs[1].b *= 2"); g.note("xs")
        if more: g.w("xs[0].d.append(n)"); g.note("xs[0].d", "xs[1].d", "xs")
        if sub: g.w(f"s = D{k}s(n, 'sub', 2.0{', [1]' if more else ''}, e=7)"); g.note("s", "s.total()", f"isinstance(s, D{k})", f"s == D{k}s(n, 'sub', 2.0{', [1]' if more else ''}, e=7)")
        g.ind = 0
    for c in range(len(fams) * 2):
        for n in (r.randrange(9), r.randrange(-3, 40)): g.w(f"try: case{c}({n})"); g.w(f'except Exception as e: print("#end{c}", type(e).__name__)')
    for i in range(len(ds)): g.w(f"data{i}({r.randrange(9)})")
    return g.text()
def chain(cls, name):
    up = dict(cls); out = []
    while name: out.append(name); name = up[name]
    return out
