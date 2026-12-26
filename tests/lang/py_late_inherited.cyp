# A method of a class reads attributes that only its subclasses set, and a dataclass shows its fields only, not the attributes that
# its objects get later (compared with Python).
class Base:
    def __init__(self, name):
        self.name = name
    def describe(self):
        return f"{self.name}: {self.size}"
class Small(Base):
    def grow(self):
        self.size = 1
class Big(Base):
    def grow(self):
        self.size = 1000
s = Small("s")
s.grow()
g = Big("b")
g.grow()
print(s.describe(), g.describe())
try:
    print(Base("plain").describe())
except AttributeError as e:
    print("AttributeError:", e)

class Shape:
    def describe(self):
        return f"{self.name} with {self.sides} sides"
    def has_name(self):
        return hasattr(self, "name")
    def label(self):
        return getattr(self, "name", "?")
class Square(Shape):
    def __init__(self):
        self.name = "square"
        self.sides = 4
class Tri(Shape):
    def __init__(self, n):
        self.name = n
        self.sides = 3
class Blob(Shape):
    pass
for sh in [Square(), Tri("tri")]:
    print(sh.describe(), sh.has_name(), sh.label())
b = Blob()
print(b.has_name(), b.label())
try:
    print(b.describe())
except AttributeError as e:
    print("AttributeError:", e)

class Account:
    def total(self):
        t = 0
        for v in self.values:
            t += v * self.weight
        return t
class Weighted(Account):
    def __init__(self):
        self.weight = 2
class Loaded(Weighted):
    def load(self, vs):
        self.values = vs
a = Loaded()
a.load([1, 2, 3])
print(a.total())
try:
    Loaded().total()
except AttributeError as e:
    print("AttributeError:", e)

class Widget:
    @property
    def area(self):
        return self.w * self.h
class Box(Widget):
    def __init__(self, w, h):
        self.w = w
        self.h = h
print(Box(2, 3).area)

class Template:
    def run(self):
        self.setup()
        return self.result * 2
    def setup(self):
        pass
class Impl(Template):
    def setup(self):
        self.result = 21
print(Impl().run())
try:
    Template().run()
except AttributeError as e:
    print("AttributeError:", e)

class Sized:
    def describe(self):
        return self.size
class Fixed(Sized):
    size = 10
class Grown(Sized):
    def grow(self):
        self.size = 1000
gr = Grown()
gr.grow()
print(Fixed().describe(), gr.describe())
try:
    Grown().describe()
except AttributeError as e:
    print("AttributeError:", e)

class Doubled:
    def describe(self):
        return self.size * 2
class Preset(Doubled):
    size: int = 10
class Later(Doubled):
    def grow(self):
        self.size = 1000
lt = Later()
lt.grow()
print(Preset().describe(), lt.describe())

class Node:
    def total(self):
        return self.value + sum(c.total() for c in self.kids)
class Leaf(Node):
    def __init__(self, v):
        self.value = v
        self.kids = []
class Pair(Node):
    def __init__(self, a, b):
        self.value = 0
        self.kids = [a, b]
print(Pair(Leaf(1), Pair(Leaf(2), Leaf(3))).total())

class Counter:
    def bump(self):
        self.count += self.step
class Fast(Counter):
    def __init__(self):
        self.count = 0
        self.step = 5
f = Fast()
f.bump()
f.bump()
print(f.count)

from dataclasses import dataclass, asdict, astuple, replace
@dataclass
class P:
    x: int
    y: int = 0
    def mark(self):
        self.seen = True
p1 = P(1)
p2 = P(1)
p1.mark()
print(p1, p2, p1 == p2, p1.seen, hasattr(p2, "seen"), asdict(p1), astuple(p1))
p3 = replace(p1, y=5)
print(p3, hasattr(p3, "seen"), repr(p1))

@dataclass
class Q:
    a: int
    def __post_init__(self):
        self.double = self.a * 2
q = Q(3)
r = Q(3)
r.double = 7
print(q, q.double, q == r, r)
