# f(1, *xs): the elements of xs are arguments like written ones. They fill the parameters in turn, what is left goes to *rest, and wrong numbers raise TypeError.
from __future__ import annotations
from dataclasses import dataclass
log: list[str] = []
def v(k: str, n: int) -> int:
    log.append(k)
    return n
def fun(a: int, b: int = 2, *rest: int, k: int = 3) -> str: return f"{a} {b} {[q for q in rest]} {k}"
def free(a, b=2, *rest, k=3): return f"{a} {b} {len(rest)} {k}"
def two(a: int, b: int = 9) -> int: return a * 100 + b
def many(a: int, b: int, c: int, d: int = 4) -> int: return a * 1000 + b * 100 + c * 10 + d
def one(a: int) -> int: return a
def opt(a: int, b: int | None = None) -> str: return f"{a} {b}"
def named(a: int, *, k: int = 1) -> int: return a + k
def words(a: int, **more: int) -> str: return f"{a} {sorted(more.items())}"
class V:
    def __init__(self, a: int, b: int = 5): self.a, self.b = a, b
    def m(self, a: int, b: int = 2, *rest: int) -> str: return f"{self.a} {a} {b} {[q for q in rest]}"
    def two(self, a: int, b: int) -> int: return a - b
    def me(self) -> V:
        log.append("me")
        return self
    @staticmethod
    def s(a: int, b: int = 1) -> int: return a - b
@dataclass
class P:
    x: int
    y: int = 8
class Keeps:
    def __init__(self, *items: int): self.items = items
xs, t, none = [5, 6], (7, 8), [0][:0]
print(fun(*xs), fun(1, *xs), fun(1, 2, *xs), fun(1, *xs, 9), fun(*xs, *xs, k=0), fun(*t, *xs), fun(*[1, 2], k=4), fun(1, *[2, 3], k=4), fun(*range(5)))
print(free(*xs), free(1, *xs), free(1, 2, *xs), free(1, *xs, 9, k=0), free(1, *none))
print(two(*xs), two(*xs[:1]), two(1, *none), two(*[4], b=2), two(*[3, 4]), two(b=1, *xs[:1]), two(**{"a": 1, "b": 5}), two(1, **{"b": 5}))
print(opt(*xs), opt(*xs[:1]), words(1, c=3, **{"b": 5}), many(1, *xs, 3), many(*xs, 1, 2))
u = V(*xs)
print(u.m(*xs), u.m(1, *xs), u.m(1, 2, *xs), u.two(*xs), V.s(*xs), V.s(*xs[:1]), u.b, V(*xs[:1]).b, P(*xs), P(*xs[1:]))
u.me().m(v("a", 1), *[v("b", 2), v("c", 3)], *xs)
two(v("a", 1), *[v("b", i) for i in range(1)])
fun(v("a", 1), *xs, v("c", 2), k=v("k", 3))
print(log)
kept = Keeps(*xs)
xs.append(7)
print([q for q in kept.items], xs, max(*xs), min(4, *xs), max(*xs, 9), max(1, *none, 2))
def wrong(k: int):
    if k == 0: two(*xs)
    if k == 1: two(*none)
    if k == 2: two(*xs, b=1)
    if k == 3: many(*none)
    if k == 4: many(1, *none)
    if k == 5: many(*xs[:2])
    if k == 6: u.two(*xs)
    if k == 7: u.two(*none)
    if k == 8: V(*xs)
    if k == 9: P(*xs)
    if k == 10: one(*none)
    if k == 11: one(*xs)
    if k == 12: named(*xs, k=2)
    if k == 13: V.s(*xs)
    if k == 14: max(*none)
for k in range(15):
    try: wrong(k)
    except TypeError as e: print(k, e)
hits: list[int] = []
[hits.append(q * 2) for q in xs if q != 6]
[hits.append(i + j) for i in range(2) for j in range(2)]
print(hits)
class Q: n = 0
a, b = Q(), Q()
for (a if xs else b).n in range(3): pass
for (xs)[0] in [44, 45]: pass
print(a.n, b.n, xs)
def make(w: int):
    def f(a: int, b: int, c: int = -1) -> str: return f"{a} {b} {c} {w}"
    return f
g = make(3)
print(g(*xs[1:], 0), g(1, *xs[:2]), g(*(8, 9)), g(*t, c=0))
# *args and **kwargs together, a list for the first; the names in the texts of the exceptions
def both(a, *rest, **more) -> str: return f"{a} {rest} {sorted(more.items())}"
def words2(a: int, **more: int) -> int: return a + more.get("k", 0) + len(more)
def on(*args, **kwargs): return both(*args, **kwargs)
print(both(5, *xs, alpha=2, eta=1), both(*xs), both(*[1, 2], k=3), on(1, *xs), on(*xs, q=1), words2(1), words2(1, k=5), words2(*xs[:1], k=5))
class Outer:
    def m(self):
        def inner(a: int, b: int) -> int: return a + b
        return inner(*xs)
def last(k: int):
    if k == 0: g(*xs)
    if k == 1: Outer().m()
    if k == 2: P(*xs)
for k in range(3):
    try: last(k)
    except TypeError as e: print(k, e)
from itertools import chain, product
from math import gcd, hypot
import os.path
parts = [[1, 2], [3]]
print(list(chain(*parts)), list(chain([0], *parts)), list(chain(*parts, [4])), list(chain([0], range(2), *parts)), list(chain([0], [1])), list(chain(*parts[:0])))
print([list(p) for p in product(*parts)], [list(p) for p in product(*[[1, 2], [3]])], list(product([1, 2], "ab")), gcd(*[12, 18, 27]), gcd(*parts[0]), hypot(*parts[0]), hypot(3, *parts[0]))
names = ["a", "b"]
print(os.path.join("x", *names).replace("\\", "/"), os.path.join(*names).replace("\\", "/"), sorted(set().union(*parts)), sorted({9}.union(*parts)))
some = {1, 2, 3}
sets = [{2, 3, 4}, {3, 4, 5}]
print(sorted(some.intersection(*sets)), sorted(some.union([7], *sets)), sorted(some.difference(*sets)), sorted(some.union()), sorted(set.union(*sets)), sorted(set.intersection(*sets, some)), sorted(set.union(some, [8], (9,))))
some.update([8], *sets)
print(sorted(some))
some.update()
print(sorted(some))
try: set.union(*sets[:0])
except TypeError as e: print(e)
def total(x: float = 0.0, y: float = 0.0, *more: float) -> float:
    for z in more: y += z
    return x + y
def through(rows: list[list[int]]) -> bool: return total(0.5, *rows[0]) == 6.5 and total(*rows[0]) == 6 and total(0.5, 0.25, *rows[0]) == 6.75
print(through([[1, 2, 3]]))
def floats(a: float, b: float = 0.5, *rest: float) -> bool: return a + b + sum(rest) == 10
def mixed(ys: list[int]) -> bool: return floats(1, *ys, 3) and floats(*ys, 4, *[ys[0]]) and floats(*[4], *ys)
print(mixed([2, 4]), floats(*[1, 2, 3, 4]), floats(1.5, *[2, 6.5]))
