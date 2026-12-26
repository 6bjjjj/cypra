# Loops on all cores over parts of lists, with a divisor that stays the same, over small classes that are values, and with slices put into slices.
from dataclasses import dataclass
def work(n: int) -> int:
    t = 0
    for k in range(200): t += (n * k) % 7
    return t
calls = 0
def bound(n: int) -> int:
    global calls
    calls += 1
    return n
class Box:
    xs: list[int]
    n: int
    def __init__(self, xs: list[int], n: int):
        self.xs = xs
        self.n = n
@dataclass
class P:
    x: int
    y: int
    def __add__(self, o: "P") -> "P": return P(self.x + o.x, self.y + o.y)
    def size(self) -> int: return abs(self.x) + abs(self.y)
def total(xs: list[int], a: int, b: int, m: int) -> int:
    t = 0
    for x in xs[a:b]: t += work(x) % m + x // m
    return t
def show(xs: list[int], a: int, m: int) -> str:
    s = ""
    for i, x in enumerate(xs[a:]):
        y = work(x) // m
        if y % 3 == 0: print("at", i, x, y)
        s += str(work(y) % m) + " "
    return s
def grid(w: int, h: int) -> list[int]:
    out = [0] * (w * h)
    for i in range(w * h): out[i] = work(i % w) + i // w
    return out
def main():
    xs = [work(i) % 97 for i in range(150)]
    for a, b in [(0, 150), (3, 90), (-40, -3), (90, 20), (-500, 500), (149, 150)]: print(a, b, total(xs, a, b, 13), total(xs, a, b, -7))
    print(show(xs, 100, 11))
    print(show(xs, -45, -6))
    b = Box(xs, 9)
    print(sum([work(x) % b.n for x in b.xs[2:-2]]), max([x % b.n + work(x) for x in b.xs[:60]]))
    ys = [work(x) for x in xs[bound(20):bound(100)]]
    print(len(ys), ys[:5], calls)
    zs = [work(x + y) for x, y in zip(xs[1:], xs[:-1])]
    print(len(zs), zs[-4:])
    names = [f"n{work(x)}" for x in xs[5:80]]
    print(names[:3], sum([len(n) for n in names[10:]]))
    for n in names[60:70]: print(n + "!", work(len(n)))
    print(grid(40, 25)[-6:], sum(grid(37, 20)))
    ps = [P(work(i), i % 5 - 2) for i in range(120)]
    qs = [p + P(1, work(p.x) % 4) for p in ps]
    print(qs[:3], sum([q.size() for q in qs]), qs[119].x)
    far = P(0, 0)
    for q in qs[7:]:
        r = q + P(0, work(q.y))
        if r.size() > far.size(): far = r
    print(far)
    d: dict[int, P] = {}
    for i, q in enumerate(qs): d[work(i) % 10] = q + P(i, i)
    print(sorted([(k, v.x, v.y) for k, v in d.items()]))
    rows = [[work(i * 20 + j) for j in range(20)] for i in range(12)]
    for r in rows: r[2:5] = r[10:13]
    print(rows[3], rows[11][:6])
    flat = [0] * 240
    for i in range(12): flat[i * 20:i * 20 + 20] = rows[i][:20]
    print(flat[43:49], sum(flat))
    try: print(total(xs, 0, 100, 0))
    except ZeroDivisionError: print("division")
    zero = [5, 3, 0, 2] * 10
    try:
        for i in range(40): xs[i] = work(i) % zero[i]
    except ZeroDivisionError: print("division", xs[:5])
main()
def header(n: int):
    # the loop changes what its header was made from
    xs = [work(i) % 50 for i in range(n)]
    a, b = 2, n - 2
    t = 0
    for x in xs[a:b]:
        t += work(x) % 7
        a += 1
        b -= 2
    print(t, a, b)
    m = n
    for i in range(m):
        t += work(i) % 5
        m = work(i) % 9
    print(t, m)
    ys = xs
    for y in ys:
        ys = [y, work(y)]
        t += work(y)
    print(t, ys)
    k = 3
    for i, x in enumerate(xs[k:], k):
        k = work(x) % 4
        if x % 5 == 2: print(i, x, k)
    print(k)
header(60)
