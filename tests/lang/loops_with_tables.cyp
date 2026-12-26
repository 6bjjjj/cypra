# Look-ups in tables, counters with steps and several elements at once, in loops that run in blocks without tests. A place that is only right
# because a check before it was passed must never be touched when that check would have failed.
SET = b"ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
def encode(d: list[u8]) -> list[u8]:
    out: list[u8] = []
    n = len(d) // 3 * 3
    for i in range(0, n, 3):
        v = int(d[i]) << 16 | int(d[i + 1]) << 8 | int(d[i + 2])
        out += [SET[v >> 18], SET[v >> 12 & 63], SET[v >> 6 & 63], SET[v & 63]]
    return out
def translate(d: list[u8], table: list[int]) -> tuple[int, int]:             # a table that may be too short
    s, k = 0, 0
    try:
        for x in d:
            s += table[x]
            k += 1
    except IndexError: return s, -k
    return s, k
def translated(d: list[u8], table: list[u8], out: list[u8]) -> int:
    try:
        for i in range(len(d)): out[i] = table[d[i]]
    except IndexError: return -sum([int(x) for x in out])
    return sum([int(x) for x in out])
def after_check(t: list[int], b: list[u8], n: int, k: int) -> str:           # t has 256 elements; i fits in a u8 when the look-up is made
    s = 0
    try:
        for i in range(n):
            b[i] = u8(i * k)
            s += t[i * k]
    except OverflowError: return f"overflow {s} {sum([int(x) for x in b])}"
    except IndexError: return f"index {s} {sum([int(x) for x in b])}"
    return f"{s} {sum([int(x) for x in b])}"
def after_store(t: list[int], a: list[int], b: list[u8]) -> str:             # the same with a value that nobody can foresee
    s = 0
    try:
        for i in range(len(a)):
            x = a[i]
            b[i] = u8(x)
            s += t[x]
            t[x] = s & 1023
    except OverflowError: return f"overflow {s} {sum(t)} {sum([int(x) for x in b])}"
    return f"{s} {sum(t)} {sum([int(x) for x in b])}"
def written(t: list[int], b: list[u8], n: int) -> str:
    try:
        for i in range(n):
            b[i] = u8(i + 3)
            t[i + 3] = i * 2
    except OverflowError: return f"overflow {sum(t)} {len(t)}"
    except IndexError: return f"index {sum(t)} {len(t)}"
    return f"{sum(t)}"
def stepped(xs: list[int], at: int, step5: list[int]) -> tuple[int, int, int]:
    a, b, c = 0, 0, 0
    for i in range(at, len(xs), 2): a += xs[i]
    for i in range(at, len(xs) - 6, 7):
        b += xs[i] * xs[i + 6]
        c ^= i * 3
    k = 0
    for i in range(1, len(step5) * 5, 5):
        step5[k] = i + at
        k += 1
    return a, b, c
def pairs(xs: list[int], k: int) -> list[int]:
    out = [7]
    for i in range(0, len(xs), 1): out += [xs[i] + 1, xs[i] * k]
    return out
def halves(xs: list[float]) -> list[float]:
    out: list[float] = []
    for x in xs:
        if x > 1.5: out += [x / 2, x]
    return out
def rows(g: list[list[int]], pick: list[u8]) -> int:
    s = 0
    for i in range(len(pick)): s += g[pick[i] & 3][i % 5]
    return s
def main():
    for n in (0, 2, 3, 47, 48, 50, 300, 3000, 3001):
        d = [u8(i * i * 31 % 251) for i in range(n)]
        e = encode(d)
        print(n, len(e), "".join([chr(int(x)) for x in e[:40]]), sum([int(x) * (i % 97) for i, x in enumerate(e)]))
        full, short = [i * i for i in range(256)], [i * 3 for i in range(200)]
        print(translate(d, full), translate(d, short), translated(d, [u8(255 - i) for i in range(256)], [u8(1)] * n), translated(d, [u8(i) for i in range(128)], [u8(1)] * n), end=" ")
        xs = [(i * 7919) % 1000 - 300 for i in range(n)]
        five = [0] * (n // 5)
        print(stepped(xs, 0, five), stepped(xs, 3, five), sum(five), sum(pairs(xs, 3)), len(pairs(xs, -2)), sum(halves([x / 100 for x in xs])) + 0.0)
        print(rows([[1, 2, 3, 4, 5], [6, 7, 8, 9, 10], [5, 5, 5, 5, 5], [0, 1, 0, 1, 0]], d))
    for n, k in ((200, 1), (256, 1), (257, 1), (2000, 1), (500, 0), (500, 3), (90, -1), (0, 5)):
        print(after_check([i + 1 for i in range(256)], [u8(0)] * n, n, k), written([1] * 256, [u8(0)] * n, n), written([1] * 300, [u8(0)] * n, n))
    for bad in (-1, 5, 130, 700, 1999):
        for v in (256, 10 ** 15, -1):
            a = [i * 13 % 256 for i in range(2000)]
            if bad >= 0: a[bad] = v
            print(after_store([i for i in range(256)], a, [u8(0)] * 2000), end="; ")
    print()
main()
