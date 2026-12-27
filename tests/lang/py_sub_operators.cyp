# In an operator with two objects the right one is asked first when its class derives from that of the left one: always for comparisons, for the other operators when it has a reflected method of its own.
from typing import Optional

log: list[str] = []
class Point:
    def __init__(self, x: int, y: int) -> None: self.x, self.y = x, y
    def __eq__(self, o: object) -> bool:
        log.append("Point.eq")
        return isinstance(o, Point) and (self.x, self.y) == (o.x, o.y)
    def __hash__(self) -> int: return self.x
    def __lt__(self, o: "Point") -> bool:
        log.append("Point.lt")
        return self.x < o.x
    def __gt__(self, o: "Point") -> bool:
        log.append("Point.gt")
        return self.x > o.x
class Point3(Point):
    def __init__(self, x: int, y: int, z: int) -> None:
        super().__init__(x, y)
        self.z = z
    def __eq__(self, o: object) -> bool:
        log.append("Point3.eq")
        return isinstance(o, Point3) and super().__eq__(o) and self.z == o.z
    def __hash__(self) -> int: return self.x
    def __gt__(self, o: Point) -> bool:
        log.append("Point3.gt")
        return self.x + 100 > o.x
class Point4(Point3): pass
def show(*xs: bool) -> None:
    print(list(xs), log)
    log.clear()
p, q, r = Point(1, 2), Point3(1, 2, 3), Point4(1, 2, 3)
show(p == q); show(q == p); show(p != q); show(q != p); show(q == r); show(r == q); show(r == r)
show(p < q); show(q < p); show(p > q); show(q > p); show(q < r); show(r < q)
ps: list[Point] = [q]
show(p in ps, ps.count(p) == 1, ps == [p], [p] == ps)
ps = [Point(3, 3), q, Point(2, 2), r]
print([(a.x, type(a).__name__) for a in sorted(ps)], max(ps).x, min(ps).x)
log.clear()
def same(a: Point, b: Point) -> bool: return a == b
def maybe(a: Point, b: Optional[Point]) -> bool: return a == b
show(same(p, q), same(q, p), same(p, p)); show(maybe(p, q), maybe(p, None), maybe(q, None))

# the same method in both classes, but the sides change places
class Shape:
    def __init__(self, n: int) -> None: self.n = n
    def __eq__(self, o: object) -> bool: return isinstance(o, self.__class__) and self.n == o.n
    def __hash__(self) -> int: return self.n
    def __le__(self, o: "Shape") -> bool:
        print(type(self).__name__, "le", type(o).__name__, end="; ")
        return self.n <= o.n
    def __ge__(self, o: "Shape") -> bool:
        print(type(self).__name__, "ge", type(o).__name__, end="; ")
        return self.n >= o.n
class Square(Shape): pass
def all_ways(a: Shape, b: Shape) -> None:
    print(a <= b, a >= b)
for a in [Shape(1), Square(2)]:
    for b in [Shape(2), Square(1)]: all_ways(a, b)

# arithmetic
class Num:
    def __init__(self, v: int) -> None: self.v = v
    def __add__(self, o: "Num") -> str: return f"add {self.v} {o.v}"
    def __radd__(self, o: "Num") -> str: return f"radd {self.v} {o.v}"
    def __mul__(self, o: "Num") -> str: return f"mul {self.v} {o.v}"
    def __sub__(self, o: "Num") -> str: return f"sub {self.v} {o.v}"
    def __rsub__(self, o: "Num") -> str: return f"rsub {self.v} {o.v}"
class Big(Num):
    def __radd__(self, o: Num) -> str: return f"big radd {self.v} {o.v}"
    def __rmul__(self, o: Num) -> str: return f"big rmul {self.v} {o.v}"
class Huge(Big): pass
class Plus(Huge):
    def __add__(self, o: Num) -> str: return f"plus add {self.v} {o.v}"
def ops(a: Num, b: Num) -> str: return f"{a + b}, {a * b}, {a - b}"
nums: list[Num] = [Num(1), Big(2), Huge(3), Plus(4)]
for a in nums: print(" | ".join(ops(a, b) for b in nums))
print(Num(1) + Big(2), "|", Big(1) + Num(2), "|", Big(1) + Big(2), "|", Num(1) + Plus(5))

# operators that only subclasses have
class Unit:
    def __init__(self, v: float) -> None: self.v = v
class Meter(Unit):
    def __add__(self, o: Unit) -> "Meter": return Meter(self.v + o.v)
    def __radd__(self, o: Unit) -> "Meter": return Meter(o.v - self.v)
class Feet(Unit):
    def __add__(self, o: Unit) -> "Feet": return Feet(self.v + o.v * 3.0)
class Pool:
    def __init__(self) -> None: self.sum = 0.0
    def __radd__(self, o: Unit) -> "Pool":
        self.sum += o.v
        return self
def total(a: Meter, b: Unit) -> float: return (a + b).v
print(total(Meter(1.5), Unit(2.0)), total(Meter(1.5), Feet(2.0)))
pool = Pool()
for u in [Unit(1.5), Unit(2.5)]: pool = u + pool
print(pool.sum)

# untyped code
class Money:
    def __init__(self, v): self.v = v
    def __add__(self, o):
        print("Money.add", end=" ")
        return Money(self.v + o.v)
    def __radd__(self, o):
        print("Money.radd", end=" ")
        return Money(o + self.v)
    def __repr__(self): return f"M{self.v}"
class Euro(Money):
    def __radd__(self, o):
        print("Euro.radd", end=" ")
        return Euro(1000 + self.v)
m, e = Money(1), Euro(3)
print(m + m, m + e, e + m, e + e, 5 + m, 5 + e, sum([m, m]))
