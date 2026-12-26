# Lists that look as if only one function knew them, in every way that something else may get hold of them after all
from dataclasses import dataclass, field

@dataclass
class Box:
    items: list[int] = field(default_factory=list)
    name: str = ""

kept: list[list[int]] = []

def keep(xs: list[int]): kept.append(xs)
def give_back(xs: list[int]) -> list[int]: return xs
def longest(a: list[int], b: list[int]) -> list[int]: return a if len(a) >= len(b) else b
def numbers(xs: list[int]):
    for x in xs: yield x * 2
def add_to(xs: list[int], n: int = 3) -> int:
    for i in range(n): xs.append(i)
    return len(xs)

def stored(r: int):
    a = [r]
    keep(a)
    a.append(1)
    a = [r, r]
    b = Box(a, "b")
    a.append(2)
    c = []
    for i in range(r): c.append(i)
    d = {"c": c}
    c.append(-1)
    e = [r + 5]
    f = (e, 1)
    e.append(6)
    g = [7]
    h = give_back(g)
    h.append(8)
    i2 = [9]
    j = i2
    j.append(10)
    k = [1, 2, 3]
    l = [4]
    m = longest(k, l)
    m.append(0)
    print(b.items, d["c"], f[0], g, i2, k, l)

def rows(n: int) -> list[list[int]]:
    out = []
    for i in range(n):
        row = []
        for k in range(i % 3 + 1): row.append(i * k)
        out.append(row)
    return out

def swaps(a: str, b: str) -> int:
    prev = list(range(len(b) + 1))
    for i, x in enumerate(a):
        cur = [i + 1]
        for j, y in enumerate(b):
            cur.append(min(prev[j] + (x != y), prev[j + 1] + 1, cur[j] + 1))
        prev = cur
    return prev[-1]

def closures(n: int):
    xs = []
    def add(v: int):
        xs.append(v)
    for i in range(n): add(i)
    ys = [3, 1, 2]
    f = lambda k: ys[k % 3] + k
    ys.append(9)
    ys[0] = 30
    print(xs, [f(i) for i in range(4)])

def generators():
    xs = [1, 2]
    g = numbers(xs)
    print(next(g), end=" ")
    xs.append(3)
    xs[1] = 20
    print(list(g))
    ys = [5, 6]
    print(sum(numbers(ys)), [a + b for a, b in zip(xs, numbers(xs))])

# the list changes while a loop walks over it
def while_walking(n: int):
    xs = [n]
    for x in xs:
        if len(xs) < 30: xs.append(x + 1)
    print(len(xs), xs[-1])
    total = 0
    ys = [1, 2, 3]
    for y in ys:
        ys = [y * 10] * 2 + ys
        total += y
    print(total, ys)
    zs = [1, 2, 3, 4]
    for i, z in enumerate(zs):
        if z == 2: zs = []
        else: zs.append(i)
        if i > 6: break
    print(zs)

def returns(n: int) -> int:
    xs = []
    try:
        for i in range(n):
            xs.append(i)
            if i == 5: return len(xs)
    finally:
        xs.append(-1)
        print("end", xs[-2:], len(xs))
    return -len(xs)

def deep(n: int) -> int:
    xs = [n]
    if n > 0: xs.append(deep(n - 1))
    return len(xs) + xs[-1] % 7

def big(n: int):
    xs = []
    for i in range(n): xs.append(i & 1023)
    ys = [x for x in xs if x > 1000]
    zs = [x + y for x in ys for y in range(2)]
    ys += zs
    print(len(xs), len(ys), sum(xs), sum(zs), ys[:4], ys[-1])
    xs = []
    xs.append(1)
    ys = xs + ys[:2]
    print(xs, ys)

def operations():
    xs = [5, 3, 8, 1]
    xs[1:3] = [7, 7, 7]
    xs *= 2
    xs.remove(7)
    xs.sort(key=lambda v: -v)
    print(xs, xs.index(5), max(xs), sorted(xs)[:3], list(reversed(xs))[:2], 8 in xs, xs == [1], xs[::-2])
    a, b, *c = xs
    print(a, b, c)
    del xs[0]
    del xs[-2:]
    xs.insert(1, 100)
    print(xs, xs.copy() == xs, xs.pop(0), xs.pop())
    xs.clear()
    print(xs, len(xs), not xs)
    words = "b a c".split()
    words.sort()
    words.append("d")
    print("-".join(words), "".join([w.upper() for w in words if w != "a"]), ",".join(str(i) for i in range(4)))
    n = 0
    while (n := n + 1) < 4:
        part = words[n:]
        part += ["x"] * n
        if n == 2: continue
        print(part, end=" ")
    print()

# lists of lists that stay empty: what comes out of them is no list that anybody made
def nothing(n: int):
    empty: list[list[int]] = []
    row = [n]
    for row in empty: print(row)
    row.append(1)
    last = [1, 2]
    if len(empty) > 0: last = empty[0]
    last.append(3)
    d: dict[int, list[int]] = {}
    got = [4]
    got = d.get(n, [5, 6])
    got.append(7)
    print(row, last, got, [r for r in empty])
    one = [n]
    while (one := [len(one), n])[0] < 2: one.append(3)
    print(one)

def many(first: int, *rest: int) -> int: return first + len(rest)

def optional(n: int):
    best = None
    for i in range(n):
        cand = [i, i * i % 7]
        if best is None or cand[1] > best[1]: best = cand
    print(best)
    args = [1, 2, 3]
    print(many(4, *args), many(7, *args))
    x = [1.5]
    x.append(2.0)
    print(x, sum(x))

for r in range(3): stored(r)
print(kept, rows(5))
print(swaps("kitten", "sitting"), swaps("", "abc"), swaps("abc", ""))
closures(4)
generators()
while_walking(3)
print(returns(3), returns(9))
print(deep(900))
big(50000)
operations()
optional(9)
nothing(8)
# at module level
line = []
for i in range(40):
    line = []
    for k in range(i): line.append(k * i % 10)
    if i % 13 == 12: print(line, sum(line))
other = line
other.append(5)
print(len(line), line[-1])
pieces = [str(k) + ";" for k in range(30) if k % 4]
pieces += ["end"]
print("".join(pieces))
