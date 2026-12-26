# What the compiler believes about the numbers in lists and fields must hold for every way in which a number gets there: other names for the
# same list, loops, copies, parts, sums of lists, elements that move from one list to another, constructors, default values, and values that grow.
class Cell:
    def __init__(self, at: int, kind: int = 3) -> None:
        self.at = at
        self.kind = kind
        self.used = 0
class Deep(Cell):
    def __init__(self, at: int) -> None:
        super().__init__(at * 4 & 15)
        self.extra = -1
class World:
    def __init__(self) -> None:
        self.small: list[int] = [0] * 16
        self.other: list[int] = [1, 2, 3]
        self.wide: list[int] = [0] * 8
        self.turn = 8
        self.steps = 0
        self.cells: list[Cell] = [Cell(3), Cell(7, 9), Deep(5)]
def flip(w: World) -> int:
    w.turn ^= 24
    return w.turn
def grow(w: World, n: int) -> None:
    for i in range(n):
        w.wide[i % 8] = w.wide[(i + 7) % 8] * 3 + 1        # grows out of all bounds
        w.steps += w.wide[i % 8] % 5
def through(xs: list[int], v: int) -> None: xs[v % len(xs)] = v
def moved(w: World) -> list[int]:
    a = w.small.copy()
    a.append(w.other[-1])
    a.extend(w.other)
    a.insert(0, 77)
    b = a[2:9] + [k * k for k in range(4)] + w.wide[:2] * 2
    b[1:3] = [500, 600, 700]
    c = [b.pop(), b.pop(0), max(b), min(a)]
    for x in b: c.append(x - 1)
    return c
def index(w: World, k: int) -> int:
    total = 0
    for x in w.other: total += w.small[x & 15]
    i = w.small[k & 15]
    total += w.small[i & 15] + w.other[w.small[(k + 1) & 15] % 3]
    if 0 <= i < 16: total += w.small[i] * 10 + w.small[i - 16]
    return total + w.small[w.turn - 16] + w.small[w.turn & 15]
w = World()
print(flip(w), flip(w), index(w, 3), moved(w))
through(w.small, 21)
through(w.other, -5)
print(w.small, w.other, index(w, 5), index(w, -11))
for n in (3, 20, 70): grow(w, 2); print(w.wide[n % 8] % 1000003, w.steps)
for i in range(30): w.wide[i % 8] = w.wide[(i + 7) % 8] * 2 + 1
print(max(w.wide), min(w.wide), sum(w.wide) - w.wide[0])
print(moved(w))
for c in w.cells:
    c.at -= 6
    c.kind += c.at
    c.used = c.kind << 3 | c.at & 7
    print(c.at, c.kind, c.used, w.small[c.at], w.small[c.used & 15])
through(w.small, 1 << 40)
print(w.small, w.small[0] + 5, w.small[0] << 3)
names = [len(s) for s in ["a", "bcd", ""]]
names[1] -= 9
print(names, [10, 20, 30, 40, 50, 60, 70][names[1]], ["x", "y"][names[0]])
flags = [True, False]
grid = [[0] * 4 for _ in range(3)]
for y in range(3):
    for x in range(4): grid[y][x] = x - y * 2
row = grid[2]
row[0] = 99
print(grid, grid[2][0] + grid[1][3], [w.small[g[1] & 15] for g in grid])
# lists that are reached through dictionaries, conditions, results and tuples
def grouped(n: int) -> list[int]:
    groups: dict[str, list[int]] = {}
    for i in range(n): groups.setdefault("abc"[i % 3], []).append(i * 1000 + 7)
    found = groups.get("a", [])
    found.append(-5)
    pair = (groups["b"], [1])
    pair[1].append(1 << 33)
    (found if n % 2 else pair[0]).append(99 * n)
    [groups["c"], found][n % 2][0] = 123456
    for k in groups: groups[k].insert(1, len(k) - 3)
    ordered = sorted(groups["c"])
    return [ordered[len(ordered) // 2] // 100, sum(found) + 1, max(pair[0]) << 2, pair[1][1] >> 30, *groups["c"][:3]]
print(grouped(10), grouped(11))
# an element of another list first, then numbers for the fields of an object
class Sale:
    def __init__(self, who: str, count: int, cents: int) -> None:
        self.who = who
        self.count = count
        self.cents = cents
def sales(n: int) -> list[Sale]:
    names = [f"customer{i:03d}" for i in range(50)]
    out: list[Sale] = []
    for i in range(n): out.append(Sale(names[i % len(names)], 1 + i % 12, 2500 + i % 4000 * 100))
    return out
def summed(all: list[Sale]) -> None:
    by_name: dict[str, list[int]] = {}
    for s in all: by_name.setdefault(s.who, []).append(s.count * s.cents)
    for who in sorted(by_name)[:3]:
        total = sum(by_name[who])
        print(who, total / 100, total, max(by_name[who]) + 1)
summed(sales(200_000))
print(sum(s.count * s.cents * 100 for s in sales(70_000)) / 7)
