# What py_loops_that_store.cyp cannot compare with Python: numbers that do not fit.
BIG = 2 ** 62
def scaled(xs: list[int], out: list[int], k: int) -> str:
    n = 0
    try:
        for i in range(len(xs)):
            out[i] = xs[i] * k + 1
            n += 1
    except OverflowError: return f"overflow {n} {sum([v % 1000 for v in out])} {out[n - 2:n + 2]}"
    return f"{n} {sum([v % 1000 for v in out])} {out[:3]}"
def grown(xs: list[int], d: int) -> str:
    try:
        for i in range(len(xs)): xs[i] += d * i
    except OverflowError: return f"overflow {[k for k in range(len(xs)) if xs[k] % 7 == 3][:9]} {xs[-1]} {xs[0]}"
    return f"{sum([v % 1000 for v in xs])} {xs[:3]}"
def rounded(xs: list[float], out: list[int], at: int) -> str:
    try:
        for i, x in enumerate(xs): out[at + i] = int(x * 1.5) - 3
    except (OverflowError, ValueError, IndexError) as e: return f"{type(e).__name__} {out}"
    return f"{sum(out)} {out[at:at + 4]}"
def halves(xs: list[int], out: list[float]):
    for i in range(len(xs)): out[i] = xs[i] * 0.5 + 0.25
def quotients(xs: list[int], ys: list[int], out: list[float]) -> str:
    try:
        for i in range(len(xs)): out[i] = xs[i] / ys[i]
    except ZeroDivisionError: return f"zero {sum(out):.9f} {out[-1]}"
    return f"{sum(out):.9f}"
def spread(px: list[int], o: int, w: int, out: list[int], at: int) -> str:
    try:
        for x in range(w):
            v, i = px[o + x], at + 3 * x
            out[i], out[i + 1], out[i + 2] = v * 3, v + 7, v - at
    except IndexError: return f"index {out[at:at + 9]} {out[-4:]}"
    except OverflowError: return f"overflow {[k for k in range(len(out)) if out[k] != -1][-5:]}"
    return f"{sum(out)} {out[at:at + 7]}"
def itself(xs: list[int]) -> list[int]:                      # each element from the one before, which is new already
    for i in range(1, len(xs)): xs[i] = xs[i - 1] * 3 % 1009 + xs[i]
    return xs
def shifted(xs: list[int], d: int) -> list[int]:
    for i in range(8, len(xs)): xs[i] = xs[i - d] + xs[i] * 2
    return xs
def same_list(a: list[int], b: list[int]) -> int:
    for i in range(len(a) - 1):
        a[i] = b[i + 1] * 2
        b[i] = a[i] - 1
    return sum(a) + sum(b)
def far_apart(g: list[int], w: int, h: int):
    for x in range(w):
        g[x] = g[x + w] * 2 + x
        g[(h - 1) * w + x] = g[x] - 5
def downwards(xs: list[int], out: list[int]):
    n = len(xs)
    for i in range(n): out[n - 1 - i] = xs[i] * xs[i] - i
def with_sum(xs: list[int], out: list[int]) -> tuple[int, int]:
    s, t = 0, 5
    for i in range(len(xs)):
        t = xs[i] + 2
        out[i] = t * t
        s += t
    return s, t
def only_some(xs: list[int], out: list[int]):
    for i in range(len(xs)):
        if xs[i] % 3 == 1: out[i] = xs[i] * 11
def two_rows(g: list[list[int]], y: int) -> int:
    for x in range(len(g[y])): g[y][x] = g[y - 1][x] * 2 + g[y][x]
    return sum(g[y])
def bools(xs: list[int], out: list[bool], k: int):
    for i in range(len(xs)): out[i] = xs[i] * k > 40
def main():
    for at in (0, 1, 127, 128, 129, 1000, 1151, 1152, 2999):
        xs = [i % 50 for i in range(3000)]
        xs[at] = BIG
        print(at, scaled(xs, [7] * 3000, 2), scaled(xs, [7] * 3000, 1), grown([BIG - 1 + BIG if i == at else 3 for i in range(3000)], 1))
        fs = [i / 4 for i in range(3000)]
        for bad in (float("inf"), 1e30, -1e19, 9.3e18):
            fs[at] = bad
            r = rounded(fs, [0] * 3001, 1)
            print(at, bad, r[:40], len(r))
        px = [i for i in range(3000)]
        px[at] = BIG
        print(spread(px, 0, 3000, [-1] * 9001, 1))
main()
