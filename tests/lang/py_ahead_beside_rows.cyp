# Loops over rows of objects that each have a list, where the lists of later rounds are fetched ahead (beside() in cgen/quiet.rs): walked backwards, in
# parts, through tables, with ends at the limits of range(); rows that shrink, grow, are sorted, emptied or replaced in the middle; generators, closures,
# recursion, exceptions; objects whose list is not set yet. To take every row for a far one, build it with CYPRA_AHEAD=beside.
import math

class Cell:
    def __init__(self, w: int):
        self.w = w
        self.on = w % 3 == 0
        self.near: list[Cell] = []
        self.xs: list[int] = []

class Sub(Cell):
    def __init__(self, w: int):
        super().__init__(w)
        self.more: list[float] = [float(w), -0.0, math.inf]

class Late:
    def __init__(self, row: list["Late"], n: int):
        row.append(self)
        t = 0
        for c in row:
            if c is self: break
            for v in c.vals: t += v
        self.seen = t
        self.vals: list[int] = [n, n + 1]

class Opt:
    def __init__(self, k: int):
        self.k = k
        self.maybe: list[int] | None = None if k % 4 == 0 else [k, k * 2]
        self.next: Opt | None = None

class Deep:
    def __init__(self, c: Cell | None):
        self.c = c

def row_of(n: int, seed: int) -> list[Cell]:
    row = [Cell((i * 7919 + seed) % 1009) for i in range(n)]
    for i in range(n):
        for d in range(1, 9):
            if (i + d) % 5: row[i].near.append(row[(i * d + seed) % n])
        for d in range(i % 4): row[i].xs.append(i * d)
    return row

def plain(row: list[Cell]) -> int:
    t = 0
    for c in row:
        for o in c.near: t += o.w
    return t

def back(row: list[Cell], cut: int) -> int:
    t = 0
    k = 0
    for c in reversed(row):
        for o in c.near: t += o.w * (k % 5)
        k += 1
        if cut and k % 10 == 0:
            for _ in range(cut):
                if row: row.pop()
    return t * 1000 + k

def back_clear(row: list[Cell], at: int, how: int) -> int:
    t = 0
    for i, c in enumerate(reversed(row)):
        for o in c.near: t += o.w
        if i == at:
            if how == 0: row.clear()
            elif how == 1: row[:] = row[:3]
            elif how == 2: del row[5:]
            else:
                while len(row) > 100: row.pop(0)
    return t

def fore(row: list[Cell], at: int, how: int, fresh: list[Cell]) -> int:
    t = 0
    for i, c in enumerate(row):
        for o in c.near: t += o.w
        if i == at:
            if how == 0: row.clear()
            elif how == 1: row[:] = fresh
            elif how == 2: del row[at - 5:]
            elif how == 3: row.extend(fresh)
            elif how == 4: row.reverse()
            elif how == 5: row.sort(key=lambda c: c.w)
            elif how == 6: row.insert(0, fresh[0])
            elif how == 7:
                for x in row: x.near = []
            elif how == 8:
                for x in row: x.near.clear()
            elif how == 9:
                for x in row: x.near = row
            elif how == 10: row += row
        if i > 1200: break
    return t

def pairs(a: list[Cell], b: list[Cell]) -> int:
    t = 0
    for x, y in zip(a, b):
        for o in x.near: t += o.w
        for o in y.near: t -= o.w * 2
    return t

def limits(row: list[Cell]) -> int:
    t = 0
    for i, c in zip(range(2305843009213693952 - 400, 2305843009213693952), row):
        for o in c.near: t ^= o.w + (i & 1023)
    for i, c in zip(range(-2305843009213693952 + 350, -2305843009213693952, -1), row):
        for o in c.near: t ^= o.w + (i & 1023)
    for i, c in zip(range(0, 2305843009213693952, 4000000000), row):
        for o in c.near: t ^= o.w + (i & 1023)
    for i, c in enumerate(row, 2305843009213693952 - 800):
        for o in c.near: t ^= o.w + (i & 511)
    return t

def parts(row: list[Cell], a: int, b: int) -> int:
    t = 0
    for c in row[a:b]:
        for o in c.near: t += o.w
    for c in row[b:a]:
        for o in c.near: t += o.w * 3
    for i in range(a, b):
        for o in row[i].near: t += o.w * 5
    return t

def table(d: dict[int, Cell]) -> int:
    t = 0
    for c in d.values():
        for o in c.near: t += o.w
    for k, c in d.items():
        for o in c.near: t += o.w * (k % 3)
        if k % 7 == 0: c.near = []
    return t

def table_fail(d: dict[int, Cell], at: int) -> int:
    t = 0
    for k, c in d.items():
        for o in c.near: t += o.w
        if k == at: d[-1] = c
    return t

def texts(rows: list[list[str]]) -> int:
    t = 0
    for r in rows:
        for s in r: t += len(s) + (1 if s == "äöü€𝄞" else 0)
    return t

def floats(rows: list[list[float]]) -> tuple[float, int]:
    t, nan = 0.0, 0
    for r in rows:
        for x in r:
            if x != x: nan += 1
            elif math.isinf(x): nan += 100
            else: t += x
    return (t, nan)

def tuples(rows: list[tuple[str, list[int]]]) -> int:
    t = 0
    for name, xs in rows:
        for x in xs: t += x * len(name)
    return t

def opts(rows: list[Opt | None]) -> int:
    t = 0
    for o in rows:
        if o is None: continue
        m = o.maybe
        if m is not None:
            for x in m: t += x
        n = o.next
        if n is not None and n.maybe is not None:
            for x in n.maybe: t += x * 3
    return t

def deep(rows: list[Deep]) -> int:
    t = 0
    for d in rows:
        if d.c is not None:
            for o in d.c.near: t += o.w
            for x in d.c.xs: t += x
    return t

def both(row: list[Cell]) -> int:
    t = 0
    for c in row:
        for o in c.near: t += o.w
        for x in c.xs: t += x
        if isinstance(c, Sub):
            for y in c.more:
                if y < 1e9: t += int(y)
    return t

def flagged(row: list[Cell]) -> int:
    t = 0
    for c in row:
        if not c.on: continue
        for o in c.near:
            if not o.on: continue
            t += o.w
            if t % 11 == 0: break
        else:
            t += 1
    else:
        t += 7
    return t

def seldom(row: list[Cell]) -> int:
    t = 0
    for c in row:
        if c.w == 77:
            for o in c.near: t += o.w
        for k in range(1 if c.w % 32 == 0 else 0):
            for o in c.near: t += o.w * (k + 2)
        match c.w % 9:
            case 4:
                for o in c.near: t += o.w * 5
    return t

def early(row: list[Cell], limit: int) -> int:
    for i, c in enumerate(row):
        for o in c.near:
            limit -= o.w
            if limit < 0: return i
    return -1

def fails(row: list[Cell], at: int) -> int:
    t = 0
    try:
        for i, c in enumerate(row):
            for o in c.near: t += o.w // (at - i)
    except ZeroDivisionError as e:
        t += 1
    finally:
        t *= 2
    return t

def gen(row: list[Cell]):
    for c in row:
        for o in c.near:
            if o.w % 50 == 0: yield o.w

def gen_change(row: list[Cell]) -> int:
    t = 0
    for i, w in enumerate(gen(row)):
        t += w
        if i % 3 == 0 and len(row) > 20:
            for _ in range(15): row.pop()
        if i == 2: row.extend([Cell(100 + k) for k in range(300)])
    return t

def recurse(row: list[Cell], depth: int) -> int:
    t = 0
    for i, c in enumerate(row):
        for o in c.near: t += o.w
        if depth and i % 97 == 5: t += recurse(row, depth - 1)
        if depth == 1 and i % 50 == 0: row.pop()
    return t

def closure(row: list[Cell]):
    def f(k: int) -> int:
        nonlocal row
        t = 0
        for i, c in enumerate(row):
            for o in c.near: t += o.w * k
            if i == 100: row = row[:200]
        return t
    return f

def make(n: int) -> int:
    t = 0
    for c in [Cell(i) for i in range(n)]:
        c.near = [Cell(c.w + 1), Cell(c.w + 2)]
        for o in c.near: t += o.w
    return t

def two(rows: list[list[Cell]]) -> int:
    t = 0
    for y in range(1, len(rows) - 1):
        up, here = rows[y - 1], rows[y]
        for x, c in enumerate(here):
            for o in c.near: t += o.w - up[x].w
    return t

def garbage(row: list[Cell]) -> int:
    t = 0
    for i, c in enumerate(row):
        for o in c.near: t += o.w
        if i + 5 < len(row): row[i + 5] = Cell(i % 77)
        c.near = [Cell(k) for k in range(i % 6)]
        for o in c.near: t += o.w
    return t

def main():
    keep = [row_of(300, s) for s in range(100)]
    print(sum(plain(r) for r in keep))
    for n in (0, 1, 2, 3, 191, 192, 193, 194, 240, 241, 500, 3000):
        r = row_of(n, 11) if n else []
        print(n, plain(r), back(r[:], 0), back(r[:], 3), flagged(r), both(r), deep([Deep(None if c.w % 9 == 0 else c) for c in r]))
    for at in (0, 100, 250, 449):
        for how in range(4): print("back", at, how, back_clear(row_of(450, at), at, how))
        for how in range(11): print("fore", at, how, fore(row_of(450, at), at, how, row_of(280, 5)))
    r = row_of(700, 3)
    print(seldom(r), sum(seldom(k) for k in keep), sum(plain(r) for _ in range(5)))
    print(pairs(r, keep[3]), pairs(keep[4], r), pairs(r, r), pairs([], r))
    print(limits(r))
    for a, b in ((0, 700), (100, 690), (690, 10), (-300, 700), (5, 5)): print(parts(r, a, b) if a >= 0 else parts(r, 0, b))
    d = {i: c for i, c in enumerate(row_of(900, 8))}
    for i in range(0, 900, 3): del d[i]
    print(table(d), table(d))
    for at in (100, 898, 5000):
        try: print(table_fail(d, at))
        except RuntimeError as e: print("stopped", e)
    print(texts([["a" * (i % 30), "äöü€𝄞", ""] for i in range(600)] + [[]] * 300))
    print(floats([[float(i), -0.0, math.nan, math.inf, -math.inf, 1e-320] for i in range(500)] + [[] for _ in range(200)]))
    print(tuples([("ü" * (i % 5), [i, i * i]) for i in range(500)]))
    os: list[Opt | None] = [None if i % 6 == 0 else Opt(i) for i in range(800)]
    for i in range(799):
        o = os[i]
        if o is not None: o.next = os[i + 1]
    print(opts(os), opts([None] * 500), opts([]))
    subs: list[Cell] = [Sub(i) if i % 2 else Cell(i) for i in range(600)]
    for i in range(600): subs[i].near = [subs[599 - i], subs[i]]
    print(both(subs), plain(subs), plain([subs[0]] * 1000))
    print([early(r, k) for k in (0, 1000, 500000, 10**12)], [fails(r, k) for k in (0, 5, 300, 699, 700)])
    print(gen_change(row_of(400, 2)), sum(gen(r)))
    print(recurse(row_of(400, 6), 2))
    f = closure(row_of(500, 9))
    print(f(1), f(2), f(3))
    print(make(1000), two(keep))
    late: list[Late] = []
    for i in range(420): Late(late, i)
    print(sum(c.seen for c in late))
    print(garbage(row_of(1500, 4)))
    print(sum(plain(r) for r in keep))

main()
