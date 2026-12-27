# The values in a class body are calculated once, when the class is made; a cached property remembers None, and total_ordering calls the methods that Python calls.
from functools import cached_property, total_ordering
from typing import Optional
log: list[str] = []
def make(n: str) -> int:
    log.append(n)
    return len(log)
START = 3
class A:
    a = START
    b = make("b")
    d = START * 2 + 1
    def set(self) -> None:
        self.a += 1
        self.b = make("set")
START = 10
x, y = A(), A()
x.set()
print(x.a, x.b, y.a, y.b, y.d, A.a, A.b, log)
class B(A):
    a = START
    f = A.b + 1
    g = make("g")
START = 11
z = B(); z.g = 5
print(z.a, z.b, z.f, z.g, B().g, B.a, B.f, B.g, A().a, log)
class P:
    def __init__(self, t: str) -> None:
        self.t = t
        self.runs = 0
    @cached_property
    def num(self):
        self.runs += 1
        return int(self.t) if self.t.isdigit() else None
    @cached_property
    def word(self) -> str:
        self.runs += 10
        return self.t * 2
    @cached_property
    def deep(self) -> "Optional[P]":
        self.runs += 100
        return P(self.t[1:]) if self.t else None
for t in ("12", "ab", ""):
    p = P(t)
    print(p.num, p.num, p.word, p.word, p.deep.t if p.deep else None, p.deep is p.deep, p.runs)
calls: list[str] = []
@total_ordering
class T:
    def __init__(self, n: int) -> None: self.n = n
    def __eq__(self, o: object) -> bool:
        calls.append("eq")
        return isinstance(o, T) and self.n % 10 == o.n % 10
    def __gt__(self, o: "T") -> bool:
        calls.append("gt")
        return self.n > o.n
@total_ordering
class L:
    def __init__(self, n: int) -> None: self.n = n
    def __eq__(self, o: object) -> bool: return isinstance(o, L) and self.n % 10 == o.n % 10
    def __le__(self, o: "L") -> bool: return self.n <= o.n
@total_ordering
class G:
    def __init__(self, n: int) -> None: self.n = n
    def __eq__(self, o: object) -> bool: return isinstance(o, G) and self.n % 10 == o.n % 10
    def __ge__(self, o: "G") -> bool: return self.n >= o.n
for a, b in ((3, 13), (13, 3), (3, 4), (4, 4)):
    print(T(a) < T(b), T(a) <= T(b), T(a) > T(b), T(a) >= T(b), len(calls), L(a) < L(b), L(a) <= L(b), L(a) > L(b), L(a) >= L(b), G(a) < G(b), G(a) <= G(b), G(a) > G(b), G(a) >= G(b))
