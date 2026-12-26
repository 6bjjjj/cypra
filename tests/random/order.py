"""The order of evaluation: every operand writes a mark into a log when it is evaluated. Assignments to all kinds of places, `op=`, calls with all kinds of arguments, comparisons,
containers, texts, slices, conditions, unpacking, del, with, for, return."""
from engine import Gen
HEAD = """from __future__ import annotations
log: list[str] = []
def f(k: str, n: int) -> int:
    log.append(k)
    return n
def fs(k: str, s: str) -> str:
    log.append(k)
    return s
def fb(k: str, b: bool) -> bool:
    log.append(k)
    return b
class V:
    def __init__(self, n: int):
        self.n = n
        self.t = n
        self.xs = [n, n + 1, n + 2, n + 3]
        self.d = {0: n, 1: n}
        self.rows = [[n, 0, 1], [1, n, 2]]
        self.kids: list[V] = []
        self.w = W(n)
        self.ws = [W(n), W(n + 1)]
    def __getitem__(self, i: int) -> int:
        log.append("get")
        return self.xs[i % 4]
    def __setitem__(self, i: int, v: int):
        log.append(f"set{i},{v}")
        self.xs[i % 4] = v
    @property
    def p(self) -> int:
        log.append("p")
        return self.t
    @p.setter
    def p(self, v: int):
        log.append(f"p={v}")
        self.t = v
    @property
    def first(self) -> V:
        log.append("first")
        return self.kids[0] if self.kids else self
    def call(self, a: int, b: int = 2, *r: int, k: int = 3) -> int:
        log.append(f"call{a},{b},{len(r)},{k}")
        return a + b * k
    def me(self, a: int) -> V:
        log.append(f"me{a}")
        return self
class W:
    def __init__(self, n: int): self.n = n
    def __add__(self, o: W) -> W:
        log.append("add")
        return W(self.n + o.n)
    def __iadd__(self, o: W) -> W:
        log.append("iadd")
        self.n += o.n
        return self
    def __sub__(self, o: W) -> W:
        log.append("sub")
        return W(self.n - o.n)
    def __lt__(self, o: W) -> bool:
        log.append("lt")
        return self.n < o.n
    def __eq__(self, o: W) -> bool:
        log.append("eq")
        return self.n == o.n
    def __hash__(self) -> int: return self.n
    def __contains__(self, n: int) -> bool:
        log.append("in")
        return n == self.n
    def __enter__(self) -> W:
        log.append("enter")
        return self
    def __exit__(self, a, b, c): log.append("exit")
top = V(1)
top.kids = [V(2), V(3)]
count = 0
def o(k: str) -> V:
    log.append(k)
    return top.kids[len(log) % 2]
def w(k: str, n: int) -> W:
    log.append(k)
    return W(n)
def l(k: str) -> list[int]:
    log.append(k)
    return top.xs
def d(k: str) -> dict[int, int]:
    log.append(k)
    return top.d
def bump(k: str) -> int:
    global count
    count += 3
    top.n += 1
    top.xs[0] += 1
    top.kids.reverse()
    log.append(k)
    return count
def fun(a: int, b: int = 2, *r: int, k: int = 3, **kw: int) -> int: return a + 10 * b + 100 * k + len(r) + len(kw)
def show(n: int):
    global count
    print(n, " ".join(log), top.n, top.t, top.xs, top.d, top.rows, top.w.n, [q.n for q in top.ws], [(q.n, q.t, q.xs, q.w.n) for q in top.kids], count)
    log.clear()
    top.xs, top.d, top.rows, top.kids = [1, 2, 3, 4], {0: 1, 1: 1}, [[0, 1, 2], [3, 4, 5]], [V(2), V(3)]
    top.n = top.t = count = 1
"""
def mark(g): g.count += 1; return f"a{g.count}"
def leaf(g): return f'f("{mark(g)}", {g.r.randrange(4)})'
def text(g): return f'fs("{mark(g)}", "{g.r.choice(["x", "yy", "k 1"])}")'
def truth(g): return f'fb("{mark(g)}", {g.chance(.5)})'
def obj(g): return f'o("{mark(g)}")'
def thing(g): return f'w("{mark(g)}", {g.r.randrange(4)})'
def lst(g): return f'l("{mark(g)}")'
def dic(g): return f'd("{mark(g)}")'
def bump(g): return f'bump("{mark(g)}")'
RULES = {
    "int0": [leaf, leaf, leaf, bump, "count", "top.n", "top.xs[0]"], "small0": [leaf], "text0": [text], "bool0": [truth], "obj0": [obj, obj, "top", "top.kids[0]"], "thing0": [thing, "top.w"], "list0": [lst, "top.xs"], "dict0": [dic, "top.d"],
    "int": ["(<int> + <int>)", "(<int> - <int>)", "(<int> * <int>)", "(<int> // (<small0> + 1))", "(<int> % (<small0> + 1))", "(<small0> ** <small0>)", "(<int> if <bool> else <int>)", "<list>[<small0>]", "<obj>[<int>]", "<obj>.p", "<obj>.n", "<dict>.get(<int>, <int>)", "<obj>.call(<int>)", "<obj>.call(<int>, <int>, <int>)", "<obj>.call(<int>, k=<int>, b=<int>)", "<obj>.call(*[<int>, <int>], k=<int>)",
            "fun(<int>, k=<int>, b=<int>)", "fun(<int>, <int>, <int>, k=<int>)", "fun(b=<int>, a=<int>)", "fun(<int>, x=<int>, k=<int>, y=<int>)", "max(<int>, <int>, <int>)", "min(<int>, <int>)", "divmod(<int>, <small0> + 1)[0]", "pow(<small0>, <small0>, <small0> + 1)", "sum([<int>, <int>])", "len(<text>)", "(<int>, <int>)[1]", "[<int>, <int>][<small0> % 2]", "({<int>: <int>, <int>: <int>}.get(<small0>, 7))", "int(<bool>)", "abs(<int>)", "(<int> or <int>)", "(<int> and <int>)", "(<int> & <int>)", "(<int> << <small0>)", "(lambda a, b: a - b)(<int>, <int>)", "top.rows[<small0> % 2][<small0> % 3]", "<thing>.n", "sum([<int> + i for i in range(<small0>)])", "<text>.count(<text>)", "<text>.find(<text>, <small0>)"],
    "text": ["(<text> + <text>)", "f\"{<int>} {<int>:>{<small0>}} {<text>}\"", "(\"%d %s\" % (<int>, <text>))", "\"{} {}\".format(<int>, <text>)", "\"{b} {a}\".format(a=<int>, b=<int>)", "str(<int>)", "<text>[<small0>:<small0> + 3]", "\",\".join([<text>, <text>])", "<text>.replace(<text>, <text>)", "(<text> * <small0>)", "(<text> if <bool> else <text>)"],
    "bool": ["<int> < <int>", "<int> < <int> <= <int>", "<int> == <int>", "<int> in [<int>, <int>]", "<int> not in (<int>, <int>, <int>)", "<int> in <list>", "<int> in <dict>", "not <bool>", "(<bool> and <bool>)", "(<bool> or <bool>)", "<thing> < <thing>", "<thing> == <thing>", "<thing> != <thing>", "<int> in <thing>", "<text> < <text>", "<thing> > <thing>", "(<int>, <int>) < (<int>, <int>)", "any([<bool>, <bool>])", "<int> > <int> > <int>"],
    "obj": ["<obj>.me(<int>)", "<obj>.first", "top.kids[<small0> % 2]", "(<obj> if <bool> else <obj>)"],
    "thing": ["(<thing> + <thing>)", "(<thing> - <thing>)", "<obj>.w", "top.ws[<small0> % 2]", "W(<int>)"],
    "list": ["<list>[<small0>:]", "[<int>, <int>, <int>, <int>, <int>]", "(<list> + [<int>, <int>, <int>, <int>])", "sorted(<list>, reverse=<bool>)", "[*<list>, <int>, *<list>]", "<obj>.xs", "<list>[::-1]", "(<list>[<small0>:<small0> + 9] + [1, 2, 3, 4])"],
    "dict": ["{<int>: <int>, <int>: <int>}", "{**<dict>, <int>: <int>}", "(<dict> | <dict>)", "{i: <int> for i in range(<small0>)}"],
    # places
    "place": ["<obj>.n", "<obj>.p", "<obj>.p", "<obj>[<int>]", "<obj>[<int>]", "<list0>[<small0>]", "<dict0>[<int>]", "<obj>.xs[<small0>]", "top.rows[<small0> % 2][<small0> % 3]", "<obj>.first.p", "<obj>.first[<int>]", "count", "x", "<obj>.first.n", "<obj>.me(<int>).p"],
    "known": ["<obj>.n", "<obj>.p", "<obj>.p", "<obj>[<int>]", "<obj>[<int>]", "<list0>[<small0>]", "<dict0>[<small0> % 2]", "<obj>.xs[<small0>]", "top.rows[<small0> % 2][<small0> % 3]", "<obj>.first.p", "<obj>.first[<int>]", "count", "x", "<obj>.me(<int>).n", "<obj>.me(<int>).p"],
    "own": ["<obj>.w", "top.ws[<small0> % 2]", "<obj>.first.w", "<obj>.me(<int>).ws[<small0> % 2]"],
}
LINES = ["<place> = <int>", "<place> = <int>", "<place> = <place> = <int>", "<place>, <place> = <int>, <int>", "<place>, <place> = [<int>, <int>]", "<place>, (<place>, <place>) = <int>, (<int>, <int>)", "<known> += <int>", "<known> += <int>", "<known> -= <int>", "<known> *= <int>", "<known> //= <small0> + 1", "<own> += <thing>", "<own> -= <thing>", "<own> = <thing>", "<place>, *rest = <list>",
         "x = <int>", "s = <text>", "print(<int>, <text>, <bool>)", "print(<int>, <int>, sep=<text>)", "print(<list>, <dict>)", "print(<thing>.n, <obj>.n)", "del <list0>[<small0>]", "<list0>[<small0>:<small0> + 1] = [<int>, <int>]", "del top.kids[<small0> % 2:]", "for <place> in [<int>, <int>]: log.append('b')", "if <bool>: log.append('yes')\nelif <bool>: log.append('elif')", "assert <int> >= 0 or True, <text>", "<list0>.append(<int>)", "<list0>.insert(<small0>, <int>)", "<dict0>.setdefault(<int>, <int>)", "<dict0>.update({<int>: <int>})", "with <thing> as q, <thing> as r: log.append(str(q.n + r.n))", "print([(i, j) for i in range(<small0>) for j in range(<small0>) if <bool>])", "i = 0\nwhile i < 3 and <bool>: i += <small0> + 1", "x = y = <int>", "(<known>) += <int>" if False else "<known> |= <int>", "<list0> += [<int>, <int>]" if False else "<obj>.xs += [<int>, <int>]", "<dict0>.pop(<int>, <int>)", "print((x := <int>) + x, <int>)", "x = back(<int>, <int>)", "print(top.xs is <list0>)"]
def program(seed):
    g = Gen(seed, RULES); g.w(HEAD); g.w("def back(a: int, b: int) -> int: return a - b + f('back', 1)")
    for c in range(12):
        g.w(f"def case{c}():"); g.ind = 1; g.w("global count\nx, y, s, rest = 1, 2, '', [0]")
        for k in range(8):
            t = g.r.choice(LINES); parts = [engine_fill(g, t, g.r.choice([1, 2, 2, 3])) for _ in range(1)]
            g.w("try:"); g.ind += 1; g.w(parts[0]); g.ind -= 1; g.w("except Exception as e: log.append(type(e).__name__)"); g.label += 1; g.w("print(x, y, s, rest)"); g.w(f'show({g.label})')
        g.ind = 0; g.w(f"case{c}()")
    return g.text()
def engine_fill(g, t, d):
    from engine import PLACE
    return PLACE.sub(lambda m: g.e(m[1], d), t)
