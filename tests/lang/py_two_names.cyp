# Two names for one list, and lists that are the variable of the loop: what a loop appends goes to the end of the list, whatever its name is.
def twice(xs: list[int], a: list[int], b: list[int]) -> str:
    for x in xs:
        a.append(x)
        b.append(x + 100)
    return f"{len(a)} {len(b)} {a[-3:]} {b[-3:]}"
def rows(keep: list[list[int]], n: int) -> list[list[int]]:
    for k in keep: k.append(n)
    for i, k in enumerate(keep): k.append(i)
    return keep
def filtered(keep: list[list[int]], xs: list[int]) -> list[list[int]]:
    for k, x in zip(keep, xs):
        if x % 3: k.append(x)
    return keep
def lengths(xs: list[int], a: list[int], b: list[int]) -> list[int]:
    for x in xs: a.append(x * 3 + len(b))
    return a[-3:]
def lengths_filtered(xs: list[int], a: list[int], b: list[int]) -> list[int]:
    for x in xs:
        if x > len(b) - 60: a.append(x)
    return a[-3:]
def two_filters(xs: list[int], a: list[int], b: list[int]) -> tuple[int, int, list[int]]:
    for x in xs:
        if x % 2 == 0: a.append(x)
        if x % 5 == 0: b.append(-x)
    return len(a), len(b), a[-4:]
def growing(a: list[int], b: list[int]) -> int:
    n = 0
    for x in a:
        n += 1
        if x < 40: b.append(x + 20)
    return n
def summed(xs: list[int], a: list[int], b: list[int]) -> int:
    s = 0
    for i in range(len(xs)):
        a.append(xs[i])
        s += b[i] + len(b)
    return s
class Two:
    def __init__(self, xs: list[int]):
        self.a = xs
        self.b = xs
    def fill(self, n: int):
        a, b = self.a, self.b
        for i in range(n):
            a.append(i)
            b.append(-i)
def rows_grow(b: list[int], g: list[list[int]], n: int) -> int:
    s = 0
    for i in range(len(b)):
        for row in g: row.append(n)
        b[i % 5] = b[(i + 1) % 7] + len(b)
        s += b[i] + g[1][i]
    return s
def picked(b: list[int], g: list[list[int]], n: int) -> int:
    s = 0
    for i in range(n):
        row = g[i % 2]
        s += b[i]
        row.append(s % 100)
        s += len(b) + b[len(b) - 1]
    return s
def own(xs: list[int]) -> list[int]:
    n = len(xs)
    ys = xs
    for i in range(n): ys.append(xs[i] * 2)
    return xs
def main():
    xs = list(range(50))
    a: list[int] = []
    print(twice(xs, a, a))
    b: list[int] = [7]
    print(twice(xs, a, b), len(a))
    r = rows([[i] for i in range(40)], 5)
    print(r[:3], r[39], sum(len(x) for x in r))
    same = [1]
    print(rows([same] * 30, 9)[4])
    print(filtered([[i] for i in range(40)], xs)[:6])
    print(own(list(range(40)))[-3:], len(own(xs)))
    c: list[int] = []
    print(lengths(xs, c, c), lengths(xs, c, b), lengths(xs, b, c))
    print(lengths_filtered(xs, c, c), lengths_filtered(xs, c, b))
    print(two_filters(xs, c, c), two_filters(xs, c, b))
    d = list(range(35))
    print(growing(d, d), growing(d, c), len(d), len(c))
    e = [1]
    print(summed(list(range(60)), e, e), summed(list(range(60)), e, d))
    t = Two([3, 4])
    t.fill(40)
    print(len(t.a), t.b[-3:], t.a[:5])
    b = list(range(20))
    print(rows_grow(b, [b, list(range(50)), [1]], 9), len(b), rows_grow(b, [[1], list(range(50)), [2]], 9), len(b))
    print(picked(b, [b, [3]], 15), len(b), picked(b, [[3], b], 15), b[-4:])
main()
