def f(xs: list[float]):
    best: float? = None
    best = 2.5
    for v in xs:
        if v < best: best = v
    print(best)
f([3.0, 1.0])
def g(xs: list[int?]):
    cur: int? = 5
    n = 0
    while cur is not None and n < 10:
        for x in xs:
            if x is None: continue
            n += x
        cur = xs[0]
    print(n, cur)
g([1, None, 2])
def h(xs: list[int?]):
    y: int? = 1
    y = 3
    for x in xs:
        print(y ?? -1)
        if x is None: continue
        y = x
        if x == 2:
            y = None
            continue
    print(y ?? -9)
h([1, 2, None, 4])
def conv(a: list[int], b: list[int], n: int) -> list[int]:
    r = [0] * (2 * n)
    for i in range(n):
        for j in range(n): r[i + j] += a[i] * b[j]
    return r
print(conv([1, 2, 3], [4, 5, 6], 3))
def flat(m: list[int], n: int, w: int) -> int:
    s = 0
    for i in range(n):
        for j in range(w): s += m[i * w + j]
    return s
print(flat([1, 2, 3, 4, 5, 6], 2, 3))
try: print(flat([1, 2, 3, 4, 5], 2, 3))
except IndexError as e: print(e)
def neg(m: list[int], k: int) -> int:
    s = 0
    for j in range(3): s = s * 10 + m[j - k]
    return s
print(neg([1, 2, 3, 4], 0), neg([1, 2, 3, 4], 2))
def shift(a: list[int], k: int):
    for i in range(len(a) - k): a[i] = a[i + k] + 1
xs = [1, 2, 3, 4, 5]
shift(xs, 2)
print(xs, 7 / 2, 20268771902834983 / 3, (1 << 62) / 3, -(1 << 62) / 7, 9007199254740993 / 1)
g1 = (x * x for x in range(4))
print(sum(g1), sum(g1))
k = 3
g2 = (x * k for x in [1, 2, 3] if x != 2)
print(next(g2), list(g2))
m = [[1, 2, 3], [4, 5, 6]]
print([sum(c) for c in zip(*m)])
a, b = zip(*[(1, "a"), (2, "b")])
print(a, b)
print(dict.fromkeys(["a", "b"], 0), {1} < {1, 2}, "abcabc".rindex("b"), f"{True:>5}|{False:d}")
