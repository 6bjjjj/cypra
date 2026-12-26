# Lists whose length never changes are kept inside of objects, on the stack or in static memory, and lists that are resized under any
# other name must not be. Each part prints what Python prints.
class Board:
    def __init__(self, n: int) -> None:
        self.cells: list[int] = [n] * 16
        self.log: list[int] = [0] * 4            # grows through another name
        self.dirs: list[int] = [1, -1, 4, -4]
        self.both: list[int] = self.dirs + [5, -5]
        self.names: list[str] = ["a", "b", "c"]
        self.flags: list[bool] = [True] * 5
        self.weights: list[float] = [0.5, 1.0, 2.5]
        self.doubled: list[float] = [w * 2 for w in self.weights]
        self.turns = 0
    def step(self) -> int:
        self.turns += 1
        t = 0
        for d in self.dirs: t = t * 3 + self.cells[5 + d]
        self.cells[self.turns] = t
        return t
def grow(xs: list[int]) -> int:
    xs.append(7)
    return len(xs)
b = Board(3)
print(grow(b.log), len(b.log), b.log)
print([b.step() for _ in range(5)], b.cells, len(b.cells), len(b.both), b.both, b.names, b.flags, b.weights, b.doubled)
c = Board(1)
c.cells[-1] = 9
print(c.cells[-1], c.cells[15], b.cells[15], c.cells == b.cells, c.cells is c.cells)
alias = c.cells
alias[0] = 100
print(c.cells[0], sum(c.cells), max(alias), sorted(alias)[-2:], alias[2:5], alias[::-1][:3], 100 in alias, alias.index(9))
for i in (16, -17):
    try: print(c.cells[i])
    except IndexError: print("index", i)

# the same field name in subclasses, and a constructor of the base class
class Base:
    def __init__(self, k: int) -> None:
        self.slots: list[int] = [k, k + 1, k + 2]
    def total(self) -> int: return sum(self.slots)
class Derived(Base):
    def __init__(self) -> None:
        super().__init__(10)
        self.more: list[int] = [0] * 8
        self.more[2] = self.slots[1]
class Again(Base):
    def __init__(self) -> None:
        super().__init__(1)
        old = self.slots
        super().__init__(5)                      # a second list: `old` keeps the first one
        old[0] = 50
        self.old = old
d = Derived()
a = Again()
print(d.total(), d.more, a.slots, a.old, a.total())

# assigned again by a method
class Changing:
    def __init__(self) -> None:
        self.xs: list[int] = [1, 2, 3]
    def swap(self) -> list[int]:
        old = self.xs
        self.xs = [4, 5, 6, 7]
        return old
e = Changing()
first = e.xs
second = e.swap()
print(first is second, first, e.xs, len(e.xs))

# resized through a tuple, a dict, a closure, a list of lists, an iterator and a default argument
class Many:
    def __init__(self) -> None:
        self.a: list[int] = [1] * 3
        self.b: list[int] = [2] * 3
        self.c: list[int] = [3] * 3
        self.d: list[int] = [4] * 3
        self.e: list[int] = [5] * 3
        self.f: list[int] = [6] * 3
m = Many()
pair = (m.a, 1)
pair[0].append(9)
table = {"b": m.b}
table["b"].insert(0, 8)
def closure():
    x = m.c
    def inner(): x.pop()
    inner()
closure()
rows = [m.d, [0]]
rows[0].clear()
def gen(v: list[int]):
    yield v
for v in gen(m.e): v.extend([1, 2])
def keep(v: list[int] = m.f): del v[0]
keep()
print(m.a, m.b, m.c, m.d, m.e, m.f, len(m.a), len(m.b), len(m.c), len(m.d), len(m.e), len(m.f))
