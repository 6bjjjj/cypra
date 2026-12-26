# sums in blocks: borders that CPython shares (nothing overflows)
def total(xs: list[int]) -> int:
    s = 0
    for x in xs: s += x
    return s
def dot(a: list[int], b: list[int]) -> int:
    s = 0
    for i in range(len(a)): s += a[i] * b[i]
    return s
def both(a: list[int], b: list[int]) -> tuple[int, int, int, int]:
    n = 0
    s = 7
    m = -1
    last = 0
    for x, y in zip(a, b):
        last = x - y
        if last > 0: n += 1
        elif x == y: continue
        s = s + x - y * 2
        m &= ~x
    return n, s, m, last
def far(n: int, start: int) -> int:
    s = 0
    for i, v in enumerate(range(n), start): s += i & 1023
    return s
def around(n: int, start: int) -> tuple[int, int]:
    s = 0
    i = 0
    for i in range(start, start + n): s += i - start
    return s, i
def table(g: list[list[int]]) -> int:
    t = 0
    for y in range(1, len(g) - 1):
        for x in range(1, len(g[y]) - 1): t += g[y - 1][x] + g[y + 1][x] - g[y][x - 1] * g[y][x + 1]
    return t
for n in [0, 1, 15, 16, 17, 127, 128, 129, 143, 144, 145, 1151, 1152, 1153, 1168, 1169, 5000]:
    for big in [100, 2 ** 25 - 1, 2 ** 25, 2 ** 25 + 1, 2 ** 26, 2 ** 31]:
        a = [(i * 7919 % 2001 - 1000) for i in range(n)]
        b = [(i * 104729 % 77) for i in range(n)]
        if n > 0:
            a[n // 2] = big
            b[n // 2] = -big
            a[-1] = -big
        print(n, big, total(a), dot(a, b), both(a, b))
    for big in [2 ** 49, 2 ** 50, 2 ** 51 - 1, 2 ** 51, 2 ** 51 + 1, 2 ** 52, 2 ** 53, 2 ** 60]:
        a = [i for i in range(n)]
        if n > 0: a[n * 2 // 3] = big
        if n > 3: a[n // 3] = -big
        print(n, big, total(a), sum(a), sum(x for x in a if x & 1), sum(1 for x in a if x > 5))
    for start in [0, -5, 2 ** 50, 2 ** 51 - 600, 2 ** 51 - 1024, 2 ** 52 - 600, -2 ** 51 - 600, -2 ** 52 + 3]: print(n, start, far(n, start), around(n, start))
print(table([[i * j for i in range(300)] for j in range(5)]))
total_all = 0
for x in range(3000): total_all += x * x
print(total_all)
