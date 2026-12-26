from enum import Enum, IntEnum, auto
from collections import namedtuple
from typing import NamedTuple, ClassVar
from dataclasses import dataclass, field

class Color(Enum):
    RED = 1
    GREEN = 2
    BLUE = 3
    def nice(self):
        return self.name.title()

class Level(IntEnum):
    LOW = 10
    HIGH = 20

class Shape(Enum):
    SQUARE = "sq"
    CIRCLE = "ci"

print(Color.RED, Color.RED.name, Color.RED.value, repr(Color.GREEN))
print([c.name for c in Color], len(Color), list(Color))
print(Color(2), Color["BLUE"], Color.RED is Color.RED, Color.RED == Color.GREEN)
print(Color.BLUE.nice(), Shape("ci"), Shape.SQUARE.value)
try:
    Color(9)
except ValueError as e:
    print(e)
print(Level.LOW < Level.HIGH, Level.HIGH == 20, Level.LOW + 5, int(Level.HIGH), sorted([Level.HIGH, Level.LOW]))
d = {Color.RED: "r", Color.BLUE: "b"}
print(d[Color.RED], Color.GREEN in d)
def describe(c):
    match c:
        case Color.RED: return "warm"
        case _: return "other"
print(describe(Color.RED), describe(Color.GREEN))

class State(Enum):
    IDLE = auto()
    BUSY = auto()
print(State.BUSY.value, State.IDLE)

Point = namedtuple("Point", ["x", "y"])
p = Point(3, 4)
print(p, p.x + p.y, p[0], p[-1], len(p))
x, y = p
print(x * y, p == Point(3, 4), p == (3, 4), p._replace(x=10), p._asdict())
pts = [Point(3, 1), Point(1, 2), Point(1, 1)]
print(sorted(pts), max(pts), Point._fields)
for a, b in pts:
    print(a, b, end="; ")
print()
Row = namedtuple("Row", "name age city", defaults=["Basra"])
print(Row("Ali", 30), Row("Sara", 25, "Erbil").city)
print({Point(0, 0): "origin"}[Point(0, 0)])

class Employee(NamedTuple):
    name: str
    salary: float = 100.0
    def raised(self):
        return self.salary * 2
e = Employee("Omar")
print(e, e.raised(), e.name)

class Counter:
    total = 0
    names = []
    limit: ClassVar[int] = 3
    def __init__(self, n):
        self.n = n
        Counter.total += 1
        self.names.append(n)
    @classmethod
    def make(cls, n):
        return cls(n * 2)
    @classmethod
    def count(cls):
        return cls.total
class Special(Counter):
    pass
a = Counter("a")
b = Special.make("b")
print(Counter.total, a.total, Special.count(), a.names, Counter.names, type(b).__name__, b.n, Counter.limit)

class Config:
    _instance = None
    def __init__(self):
        self.values = {}
    @classmethod
    def get(cls):
        if cls._instance is None:
            cls._instance = cls()
        return cls._instance
Config.get().values["a"] = 1
print(Config.get().values, Config.get() is Config.get())

@dataclass(order=True)
class Version:
    major: int
    minor: int = 0
    tags: list = field(default_factory=list, compare=False)
v = Version(1, 2)
print(v, v == Version(1, 2), v < Version(1, 3), sorted([Version(2), Version(1, 5), v]))

@dataclass(frozen=True)
class Coord:
    lat: float
    lon: float
c = Coord(1.0, 2.0)
print({c: "x"}[Coord(1.0, 2.0)], hash(c) == hash(Coord(1.0, 2.0)))
try:
    c.lat = 5.0
except Exception as e:
    print(type(e).__name__, e)

@dataclass
class Rect:
    w: float
    h: float
    area: float = field(init=False)
    kind = "rect"
    def __post_init__(self):
        self.area = self.w * self.h
r = Rect(2.0, 3.0)
print(r, r.kind, r.area)
