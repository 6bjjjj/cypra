# The largest or smallest element and its first place: cgen/largest.rs looks at several elements at a time
import random
def largest(xs: list[int]) -> tuple[int, int]:
    top = xs[0]
    at = 0
    for i in range(1, len(xs)):
        if xs[i] > top:
            top = xs[i]
            at = i
    return top, at
def smallest(xs: list[int]) -> tuple[int, int]:
    low, at = xs[0], 0
    for i in range(len(xs)):
        x = xs[i]
        if x < low:
            at = i
            low = x
    return low, at
def turned(xs: list[int], top: int) -> tuple[int, int, int]:
    at = -5
    i = -7
    for i in range(len(xs)):
        if top < xs[i]:
            top = xs[i]
            at = i
    return top, at, i                                          # the counter stays where the loop ended
def value_after(xs: list[int], low: int) -> tuple[int, int, int, int]:
    at = i = x = -9
    for i in range(2, len(xs)):
        x = xs[i]
        if low > x:
            low = x
            at = i
    return low, at, i, x
def last_wins(xs: list[int]) -> tuple[int, int]:
    top, at = -100, -1
    for i in range(len(xs)):
        if xs[i] >= top: top = xs[i]; at = i
    return top, at
def and_more(xs: list[int]) -> tuple[int, int, int]:
    top, at, n = -100, -1, 0
    for i in range(len(xs)):
        if xs[i] > top:
            top = xs[i]
            at = i
            n += 1
    return top, at, n
def two_lists(xs: list[int], ys: list[int]) -> tuple[int, int]:
    top, at = -100, -1
    for i in range(min(len(xs), len(ys))):
        if xs[i] > top:
            top = ys[i]
            at = i
    return top, at
def part(xs: list[int], a: int, n: int) -> tuple[int, int]:
    top, at = -100, -1
    for i in range(a, n):
        if xs[i] > top: top = xs[i]; at = i
    return top, at
def with_floats(xs: list[float]) -> tuple[float, int]:
    top, at = -1.0, -1
    for i in range(len(xs)):
        if xs[i] > top: top = xs[i]; at = i
    return top, at
def take(moves: list[int]) -> int:
    top = moves[0]
    at = 0
    for i in range(1, len(moves)):
        if moves[i] > top:
            top = moves[i]
            at = i
    last = moves.pop()
    if at < len(moves): moves[at] = last
    return top

random.seed(5)
total = 0
for n in list(range(1, 40)) + [63, 64, 65, 100, 1000]:
    for spread in (1, 2, 5, 1000, 1 << 62):
        xs = [random.randrange(-spread, spread) for k in range(n)]
        ys = [random.randrange(-spread, spread) for k in range(n)]
        r = [largest(xs), smallest(xs), last_wins(xs), two_lists(xs, ys)]
        assert r[0] == (max(xs), xs.index(max(xs))) and r[1] == (min(xs), xs.index(min(xs)))
        t = turned(xs, ys[0])
        v = value_after(xs, ys[-1])
        m = and_more(xs)
        for a in [t[0], t[1], t[2], v[0], v[1], v[2], v[3], m[0], m[1], m[2]] + [b for p in r for b in p]:
            total = (total * 31 + a % 1000) % 1000003
        order = xs[:]
        assert [take(order) for k in range(n)] == sorted(xs, reverse=True) and order == []
    print(n, total)
edge = [-9223372036854775807 - 1, 9223372036854775807]
for n in range(1, 13):
    xs = [edge[k * k // 3 % 2] for k in range(n)]
    print(largest(xs), smallest(xs), turned(xs, 0), turned(xs, edge[0]), turned(xs, edge[1]), value_after(xs, 0), value_after(xs, edge[0]))
print(turned([], 3), value_after([], 4), value_after([1, 2], 4), part([1, 2, 3], 2, 1), part([4, 4, 4, 4, 4], 1, 5))
for a, n in ((0, 6), (3, 9), (-2, 3), (-9, 3)):
    try: print(part([5, 6, 1, 9, 9, 2], a, n))
    except IndexError as e: print("IndexError", e)
nan = float("nan")
print(with_floats([nan, 2.0, nan, 3.0, 3.0, nan]))
