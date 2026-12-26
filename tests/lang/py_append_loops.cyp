# loops that append: aliases, exceptions in the middle, guards, all kinds of elements
from math import sqrt
def double(a: list[int]) -> int:
    out = a
    for i in range(len(a)): out.append(a[i] * 2)
    return len(out)
def other(rows: list[list[int]], k: int) -> int:
    out = rows[k]
    for i in range(len(rows[1])): out.append(rows[1][i] + rows[0][0])
    return len(out)
def each(a: list[int]) -> int:
    out = a
    for x in a:
        if len(out) > 300: break
        out.append(x + 1)
    return len(out)
def guard(xs: list[int]) -> tuple[list[int], list[float], list[float]]:
    return [1000 // v for v in xs if v], [10 / v for v in xs if v != 0], [sqrt(v) for v in xs if v >= 0]
def part(xs: list[int], ys: list[int]) -> str:
    out: list[float] = []
    n: list[int] = []
    why = ""
    try:
        for i in range(len(xs)):
            n.append(i)
            out.append(xs[i] / ys[i])
            out.append(sqrt(ys[i]))
    except ZeroDivisionError: why = "zero"
    except ValueError: why = "domain"
    except IndexError: why = "index"
    return f"{why} {len(n)} {len(out)} {out[-3:]} {n[-2:]}"
def part2(xs: list[int], ys: list[int], out: list[float]):
    for x, y in zip(xs, ys): out.append(x / y)
def part3(xs: list[int], ys: list[int], out: list[float]):
    for i in range(len(xs)): out.append(xs[i] / ys[i])
def table(n: int, m: int) -> list[list[int]]: return [[i * j - 3 for j in range(m)] for i in range(n)]
def turned(t: list[list[int]]) -> list[list[int]]: return [[t[i][j] for i in range(len(t))] for j in range(len(t[0]))]
def words(ws: list[str], k: int) -> list[str]:
    out = [ws[i - k] for i in range(k, len(ws))]
    for i in range(k, len(ws)): out.append(ws[i - k] + "!")
    for i in range(k, len(ws)):
        if ws[i - k] != "w3": out.append(ws[i - k])
    return out
def pairs(ws: list[str], a: list[int]) -> list[tuple[str, int]]: return [(ws[i], a[i] * 2) for i in range(len(ws))]
def bools(a: list[int]) -> list[bool]: return [v % 3 == 0 for v in a]
def both(a: list[int]) -> tuple[list[int], list[int], int]:
    small: list[int] = []
    large: list[int] = []
    n = 0
    for v in a:
        if v < 50: small.append(v)
        else:
            large.append(v)
            large.append(-v)
            n += v
        if v == 77: continue
        small.append(v * 3)
    return small, large, n
class Bag:
    def __init__(self):
        self.items: list[int] = []
        self.total = 0
    def fill(self, a: list[int]):
        mine = self.items
        for v in a:
            self.items.append(v)
            self.total += v
        for i in range(len(a)): mine.append(self.items[i] + a[i])
def nested(a: list[int], b: list[int]) -> list[int]:
    out: list[int] = []
    for i in range(len(a)):
        for j in range(len(b)):
            if a[i] > b[j]: out.append(a[i] * b[j])
            else: out.append(j)
    return out
def flat(rows: list[list[int]]) -> list[int]: return [v for row in rows for v in row if v % 2 == 0]
def inner(rows: list[list[int]]) -> list[int]:
    out = rows[0]
    for row in rows:
        if len(out) < 400:
            for v in row:
                if len(row) > 500: break
                out.append(v)
    return out
def seq(n: int) -> list[int]:
    d = [1, 1]
    for i in range(2, n): d.append((d[i - 1] + d[i - 2]) % 1000)
    return d
def gen(a: list[int]):
    out: list[int] = []
    for v in a:
        out.append(v)
        if len(out) == 50:
            yield sum(out)
            out = []
    yield len(out)
def digest(v: list[int]) -> str:
    h = 0
    for x in v: h = (h * 31 + x) % 1000003
    return f"{len(v)}/{h}"
for n in [1, 3, 15, 16, 17, 31, 100, 143, 200, 1300]:
    a = [(i * 37 + 11) % 100 for i in range(n)]
    b = [(i * 53) % 90 for i in range(n)]
    print(n, double(a[:]), other([a[:], b[:]], 0), other([a[:], b[:]], 1), each(a[:]))
    g = guard(b)
    print(len(g[0]), len(g[1]), len(g[2]), g[0][-3:], g[1][-3:], g[2][-3:])
    for at in [0, n // 2, n - 1]:
        for bad in [0, -4]:
            c = [v + 1 for v in b]
            c[at] = bad
            print(at, bad, part(a, c), part(a, c[:n - 1]))
            for f in [part2, part3]:
                out = [0.5]
                try: f(a, c, out)
                except ZeroDivisionError: print("zero", end=" ")
                print(len(out), out[-1])
    t = table(5, n)
    print(digest(flat(t)), digest([sum(r) for r in turned(t)]), len(turned(t)), digest(inner([a[:], b[:], a[:]])))
    ws = [f"w{i}" for i in range(n)]
    print(words(ws, 1)[-2:], len(words(ws, min(n, 2))), pairs(ws, a)[-1], bools(a)[-3:])
    s, l, m = both(a)
    print(digest(s), digest(l), m)
    bag = Bag()
    bag.fill(a)
    bag.fill(b)
    print(digest(bag.items), bag.total)
    print(digest(nested(a[:60], b[:60])), digest(seq(n + 2)), list(gen(a))[-1])
