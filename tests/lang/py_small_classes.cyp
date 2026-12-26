# Small classes whose objects never change become values inside of the compiler. Nothing of that may be seen, and those that change stay objects.
from dataclasses import dataclass, field
import math

@dataclass
class Vec:
    x: float
    y: float
    z: float = 0.0
    def __add__(self, o): return Vec(self.x + o.x, self.y + o.y, self.z + o.z)
    def __sub__(self, o): return Vec(self.x - o.x, self.y - o.y, self.z - o.z)
    def __mul__(self, k): return Vec(self.x * k, self.y * k, self.z * k)
    def dot(self, o): return self.x * o.x + self.y * o.y + self.z * o.z
    def length(self): return math.sqrt(self.dot(self))
    def unit(self): return self * (1 / self.length())
    def parts(self):
        yield self.x
        yield self.y
        yield self.z

@dataclass(frozen=True)
class Key:
    name: str
    number: int

@dataclass(order=True)
class Card:
    rank: int
    suit: str

class Plain:
    def __init__(self, a: int, b: int = 5):
        self.a = a
        self.b = b * 2
    def total(self): return self.a + self.b

class Compared:                 # == without __eq__ asks whether it is the same object
    def __init__(self, a: int):
        self.a = a

class Asked:                    # `is` does, too
    def __init__(self, a: int):
        self.a = a

@dataclass
class Moving:                   # changes: stays an object that several names share
    x: float
    y: float
    def step(self): self.x += 1

@dataclass
class Holder:
    at: Vec
    hot: Moving
    label: str

@dataclass
class Hit:
    t: float
    where: Vec
    by: Key

class Registered:
    everybody: list = []
    def __init__(self, n: int):
        self.n = n
        registry.append(self)   # hands out the object before it is finished
        self.m = n + 1

registry: list[Registered] = []

class Node:
    def __init__(self, value: int, left: "Node | None" = None, right: "Node | None" = None):
        self.value = value
        self.left = left
        self.right = right

def tree(n: int) -> Node | None:
    return None if n == 0 else Node(n, tree(n - 1), tree(n // 2))

def total(t: Node | None) -> int:
    return 0 if t is None else t.value + total(t.left) + total(t.right)

def nearest(points: list[Vec], p: Vec) -> Hit | None:
    best: Hit | None = None
    for i, q in enumerate(points):
        d = (q - p).length()
        if best is None or d < best.t:
            best = Hit(d, q, Key(f"p{i}", i))
    return best

def main():
    a, b = Vec(1.0, 2.0, 3.0), Vec(4.0, 5.0)
    c = a + b * 2
    print(a, b, c, a == Vec(1.0, 2.0, 3.0), a != b, a.dot(b), round(c.length(), 6), list(c.parts()))
    print(c.unit().length() > 0.999, [str(v) for v in (a, b)], {"a": a, "b": b})
    points = [Vec(float(i), float(i * i % 7), float(-i)) for i in range(6)]
    points[2] = points[3]
    points.append(Vec(9.0, 9.0))
    print(points[2], points[2] == points[3], points.index(Vec(4.0, 2.0, -4.0)), Vec(0.0, 0.0) in points, len(points))
    points.sort(key=lambda v: (-v.y, v.x))
    print([(v.x, v.y) for v in points], max(points, key=lambda v: v.z), sum(v.x for v in points))
    h = nearest(points, Vec(3.2, 2.0, -3.0))
    if h is not None: print(h.where, h.by, round(h.t, 3), h)
    print(nearest([], a))
    table = {Key("a", 1): a, Key("b", 2): b}
    table[Key("a", 1)] = c
    print(table[Key("a", 1)], Key("b", 2) in table, Key("b", 3) in table, len(table), sorted(table, key=lambda k: k.name))
    cards = [Card(3, "s"), Card(3, "h"), Card(1, "d")]
    print(sorted(cards), min(cards), Card(1, "z") < Card(2, "a"), cards)
    p = Plain(1)
    q = p
    print(q.total(), Plain(2, 3).total(), [Plain(i).total() for i in range(3)])
    x, y = Compared(1), Compared(1)
    print(x == y, x == x, x in [y], x in [y, x])
    m, n = Asked(1), Asked(1)
    print(m is n, m is m)
    s = Moving(1.0, 2.0)
    t = s
    t.step()
    s.y = 7.0
    print(s, t, s is t)
    k = Holder(a, s, "first")
    s.step()
    print(k, k.hot.x)
    k.hot.step()
    print(s.x)
    k.label = "second"
    k.at = b
    print(k, a)
    r = Registered(4)
    print(registry[0].m, registry[0] is r)
    print(total(tree(12)))
    f = lambda v: v * 3 + a
    print(f(b), [g(b) for g in (f, lambda v: v - a)])
    maybe: list[Vec | None] = [None, a, None]
    print([v is None for v in maybe], [v.x for v in maybe if v is not None], maybe)
    grid = [[Vec(float(i), float(j)) for j in range(3)] for i in range(2)]
    grid[1][2] = Vec(8.0, 8.0)
    print(grid[1], grid[0][0])
    where = a
    for i in range(3):
        where = where + Vec(0.5, 0.0)
    print(where, a)

main()
