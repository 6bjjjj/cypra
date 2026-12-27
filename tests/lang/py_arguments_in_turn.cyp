# The arguments of built-in functions and methods are evaluated once, all of them, and in the order of the call.
log = []
def f(x):
    log.append(str(x))
    return x
def show(*a):
    print(*a, log)
    log.clear()
d = {"a": 1}
show(d.get(f("a"), f(2)), d.get(f("b"), f(2)), d.get(f("b"), f(2.5)))
show(d.pop(f("b"), f(0)), d.pop(f("c"), f(0.5)))
class C:
    def __init__(self):
        self.d = {}
        self.n = 0
    def own(self):
        log.append("own")
        return self.d
    def load(self, k):
        self.d[k] = 7
        log.append("load " + k)
        return None if k == "z" else 5
c = C()
show(c.own().get("q", c.load("q")), c.own().get("z", c.load("z")), c.own().get("m", c.load("n")))
c.own().update([(f("k"), f(1))])
show(c.d)
c.own().update(zip(f("ab"), f([1, 2])))
show(c.d)
c.own().update({"u": f(1)}, v=len(c.d))
show(c.d)
xs = [3, 1, 2]
show(sum(f(xs), f(10)), sum((f(x) for x in xs), f(10)), sum([f(x) for x in xs], f(10)), sum(xs, start=f(1)))
show(max((f(x) for x in f(xs)), default=f(9)), min([f(x) for x in xs], default=f(9)))
show(max(f(xs), key=lambda v: -v), min(f([]), default=f(7)), max((x for x in []), default=f(8)))
show(next((f(x) for x in f(xs)), f(5)), next((x for x in f([])), f(5)), next(iter(f(xs)), f(6)))
show(sorted(f(xs), reverse=f(True)), sorted(f(xs), key=lambda v: f(-v), reverse=f(False)))
show("abc".startswith((f("x"), f("a"), f("b"))), "abc".endswith((f("c"), f("a"))), f("a") in (f("a"), f("b")))
show(divmod(f(7), f(2)), round(f(2.567), f(1)), pow(f(2), f(5)), max(f(1), f(2), f(3)), min(f("b"), f("a")))
s = {1}
s.update(f([2]), [len(s)])
show(sorted(s))
print("x".join([f("a"), f("b")]), [f(1), f(2)][f(0)], log)
log.clear()
class Box:
    size: int = 1
    def m(self) -> int: return 1
class Sub(Box): pass
def make(n: int) -> Box:
    log.append(f"make {n}")
    return Box()
def pair(n: int) -> tuple[int, int]:
    log.append(f"pair {n}")
    return (n, n)
show(callable(make(1)), callable(f(1)), isinstance(make(2), Sub), len(pair(3)), len(pair(4)) == 2, type(make(5)).__name__)
show(hasattr(make(6), "m"), hasattr(make(7), "zz"), getattr(make(8), "zz", f(8)), getattr(make(9), "size", f(9)), getattr(make(10), "zz", 1))
class Late:
    def __init__(self, n: int) -> None:
        if n > 1: self.n = n
def late(n: int) -> Late:
    log.append(f"late {n}")
    return Late(n)
show(getattr(late(2), "n", f(5)), getattr(late(1), "n", f(6)))
class Bank:
    def __init__(self) -> None: self.base = 100
    def drain(self) -> list[int]:
        self.base = 7
        return [1, 2, 3]
b = Bank()
print(sum(b.drain(), b.base), b.base, sum([-0.0, -0.0], -0.0), sum([-0.0]), sum([0.1] * 10, 0.0), sum([0.1] * 10))
rows: list[int] = []
def table(n: str) -> dict[str, int]:
    rows.append(len(rows))
    return tables.setdefault(n, {})
tables: dict[str, dict[str, int]] = {}
table("x").update([(f"k{i}", i) for i in rows]); table("y").update(zip("ab", rows)); print(tables)
class Sign:
    def __init__(self) -> None: self.s = 1
    def flip(self) -> bool:
        self.s = -self.s
        return self.s < 0
g = Sign(); ys = [3, 1, 2]
print(sorted(ys, key=lambda v: v * g.s, reverse=g.flip()), g.s, sorted(ys, reverse=g.flip(), key=lambda v: v * g.s), g.s)
log.clear()
class Named:
    def __init__(self, n): self.name = n
    def __str__(self): return "N"
def first(xs):
    log.append("first")
    return xs[0]
def shown(xs):
    if hasattr(xs[0], "name"): return xs[0].name
    return str(xs[0])
def tern(xs): return first(xs).name if hasattr(first(xs), "name") else str(first(xs))
def neg(xs):
    if not hasattr(first(xs), "name"): return str(first(xs))
    else: return first(xs).name + "!"
def both(xs): return hasattr(first(xs), "name") and first(xs).name == "a"
def either(xs):
    if not hasattr(xs[0], "name") or xs[0].name == "q": return "plain or q"
    return "named"
print(shown([Named("a")]), shown([4]), tern([Named("b")]), tern([4]), neg([Named("c")]), neg([4]), both([Named("a")]), both([3]), either([Named("q")]), either([Named("z")]), either([1]), len(log))
try: print(hasattr([Named("x")][5], "name"))
except IndexError as e: print(e)
try: print(shown([1][1:]))
except IndexError as e: print(e)
