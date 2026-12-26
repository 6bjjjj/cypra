# Loops over parts of lists and over tuples: without a copy where nobody can tell the difference (cgen/steady.rs)
xs = [10, 11, 12, 13, 14, 15, 16]
ends = [0, 1, 3, 6, 7, 8, 100, -1, -3, -7, -8, -100, 9223372036854775807, -9223372036854775807]
def total(xs: list[int], a: int, b: int) -> int:
    t = 0
    for x in xs[a:b]: t = t * 17 % 1000003 + x
    return t
print([total(xs, a, b) for a in ends for b in ends], total([], 0, 5))
def parts(xs: list[int], k: int) -> list[int]:
    out: list[int] = []
    for x in xs[k:]: out.append(x)
    for x in xs[:k]: out.append(-x)
    for x in xs[:]: out.append(x * 100)
    for x in reversed(xs[k:-1]): out.append(x)
    for i, x in enumerate(xs[1:k]): out.append(i * x)
    for x, y in zip(xs[k:], xs[:k]): out.append(x * 1000 + y)
    for x, y in zip(xs[1:], xs): out.append(x - y)
    for x in xs[::2]: out.append(x)
    for x in xs[k:0:-1]: out.append(x)
    return out
for k in range(-8, 9, 3): print(parts(xs, k))
print(sum(xs[2:5]), min(xs[2:5]), max(xs[2:5]), any(x > 13 for x in xs[:4]), all(x > 13 for x in xs[4:]), sum(x * x for x in xs[-3:]), [x for x in xs[1:-1] if x % 2], sorted({x for x in xs[5:]}), sorted(xs[3:], reverse=True))
print(max(xs[7:], default=0), sum(xs[7:]), [y for x in [[1, 2, 3], [4, 5, 6]] for y in x[1:]])

# the loop changes the list, under this or another name: the part is what it was at the start
def appends(xs: list[int]) -> int:
    n = 0
    for x in xs[1:]:
        xs.append(x)
        n += x
    return n
def sets(xs: list[int], ys: list[int]) -> list[int]:
    out: list[int] = []
    for i, x in enumerate(xs[:4]):
        ys[(i + 1) % len(ys)] = 0
        out.append(x)
    return out
def clears(xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs[1:4]:
        out.append(x)
        xs.clear()
    return out
def wipe(xs: list[int]):
    for i in range(len(xs)): xs[i] = -1
def calls(xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs[1:4]:
        out.append(x)
        wipe(xs)
    return out
def swaps(xs: list[int]) -> list[int]:
    out: list[int] = []
    for i, x in enumerate(xs[:3]):
        xs[i + 1], xs[i] = xs[i], xs[i + 1]
        out.append(x)
    return out
def sorts(xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs[1:]:
        xs.sort(reverse=len(out) % 2 == 0)
        out.append(x)
    return out
def drops(xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs[1:]:
        del xs[0]
        out.append(x)
    return out
def renames(xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs[1:]:
        xs = [x, x]
        out.append(x + len(xs))
    return out
print(appends(xs[:3]), sets(xs, xs), xs, clears(xs[:]), calls([1, 2, 3, 4, 5]), swaps([1, 2, 3, 4]), sorts([3, 1, 2, 9]), drops([1, 2, 3, 4]), renames([1, 2, 3]))
ys = [5, 6, 7, 8]
print(sets(ys, ys), clears(ys), ys)

class Box:
    def __init__(self, items: list[int]):
        self.items = items
        self.log: list[str] = []
    def bump(self):
        for i in range(len(self.items)): self.items[i] += 1
    def seen(self) -> list[int]:
        out: list[int] = []
        for x in self.items[1:]:
            self.bump()
            out.append(x)
        return out
    def quiet(self) -> int:
        n = 0
        for x in self.items[1:]:
            self.log.append(str(x))
            n += x
        return n
    def __eq__(self, o) -> bool:
        self.bump()
        return True
    def __hash__(self): return 1
b = Box([1, 2, 3])
print(b.seen(), b.quiet(), b.items, b.log)
def compares(b: Box) -> list[int]:
    out: list[int] = []
    for x in b.items[:]:
        if b == b: out.append(x)
    return out
def by_value(f, xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs[1:]:
        f(xs)
        out.append(x)
    return out
print(compares(b), b.items, by_value(wipe, [1, 2, 3]), by_value(lambda v: v.append(1), [1, 2, 3]))

# rows of a table may change while the loop walks over a part of the table
grid = [[1, 2], [3, 4], [5, 6]]
for row in grid[1:]:
    row[0] = 0
    row.append(9)
print(grid)
for row in grid[:2]: grid.append(row[:1])
print(grid)
words = ["a", "b", "c", "d"]
for w in words[1:]:
    words[0] += w
    words[-1] = w
print(words)
def halves(xs: list[int]) -> int:
    if len(xs) == 1: return xs[0]
    m = len(xs) // 2
    return max(sum(halves(xs[a:b]) for a, b in ((0, m), (m, len(xs)))), halves(xs[:m]))
print(halves(list(range(10))))

# a generator lets others run between its rounds
def lazily(xs: list[int]):
    for x in xs[1:]: yield x
    for t in ((1, 2), (3, 4)):
        for x in t: yield x * 100
zs = [1, 2, 3, 4]
for x in lazily(zs):
    zs[-1] = 77
    zs.append(5)
    print(x, end=" ")
print()
def advance(xs: list[int], g) -> list[int]:
    out: list[int] = []
    for x in xs[:3]: out.append(x + next(g))
    return out
def meddle(xs: list[int]):
    for k in range(5):
        xs[k % len(xs)] = 50
        yield k
print(advance(zs, meddle(zs)))
def leaves(xs: list[int]) -> int:
    for i, x in enumerate(xs[2:]):
        if x > 3: break
    else: return -1
    return i
print(leaves([1, 2, 3, 4, 5]), leaves([1, 2, 3]))
def slicing_changes(xs: list[int]) -> int:
    xs.append(100)
    return 1
def order(xs: list[int]) -> list[int]:
    out: list[int] = []
    for x in xs[slicing_changes(xs):]: out.append(x)
    for x, y in zip(xs[1:], [slicing_changes(xs), 2, 3, 4]): out.append(x * y)
    return out
print(order([1, 2]))

# tuples
links = [(0, 3, 1), (2, 2, 2), (3, 0, 1)]
def around(links, free: list[int], r: int) -> int:
    t = 0
    for c in links[r]: t = t * 10 + free[c]
    return t
print([around(links, [5, 6, 7, 8], r) for r in range(3)])
q = ("x", "y", "z")
for v in q: print(v, end=" ")
for i, v in enumerate(q): print(i, v, end=" ")
for a, b in zip(q, (4, 5, 6)): print(a, b, end=" ")
for v in reversed(q): print(v, end=" ")
def changes(t: tuple[int, int, int]) -> int:
    n = 0
    for x in t:
        t = (x, 0, 0)
        n += x + t[0]
    return n
print(changes((1, 2, 3)), sum(links[0]), max(links[2]), [x for x in links[1]], sum((1.5, 2.5)))
objects = (Box([1]), Box([2, 3]))
for o in objects: o.bump()
print([o.items for o in objects], sorted(q, reverse=True))
def flat(t): return [y for x in t for y in x]
print(flat(((1, 2), (3, 4), (5, 6))))

# the header changes the list after the part was taken
def later(xs: list[int]) -> list[int]:
    out: list[int] = []
    def put(k: int) -> list[int]:
        xs[1] = k
        xs.append(k)
        return [1, 2, 3]
    for x, y in zip(xs[:3], put(50)): out.append(x * 10 + y)
    for x, y in zip(xs[1:3], [put(60 + i)[i] for i in range(2)]): out.append(x * 10 + y)
    return out
print(later([1, 2, 3, 4]))
