# Loops over small numbers run in blocks in which an int takes 32 bits. Nobody may notice: large variables, large sums, signs, all lengths.
def checksum(d: list[u8], at: int, n: int) -> tuple[int, int]:
    s, t = 1, 0
    for k in range(n):
        s += int(d[at + k])
        t += (n - k) * int(d[at + k])
    return s % 65521, t % 65521
def chain(d: list[u8], low: int, high: int) -> tuple[int, int]:
    for x in d:
        low += int(x)
        high += low
    return low, high
def chain_before(d: list[i16], low: int, high: int) -> tuple[int, int]:      # high gets the sum from before this number
    for i in range(len(d)):
        high += low
        low -= int(d[i]) * 3
        if d[i] > 100: low += 7
    return low, high
def two_chains(d: list[u8], e: list[i8]) -> tuple[int, int, int, int]:
    a, b, c, f = 0, 0, 5, -5
    for i in range(len(d)):
        a += int(d[i])
        b += a
        f += c
        c += int(e[i])
    return a, b, c, f
def chain_read(d: list[u8]) -> int:                                          # low is used for something else, too
    low, high, most = 0, 0, 0
    for x in d:
        low += int(x)
        high += low
        most = max(most, low % 7)
    return high + most
def distance(a: list[u8], b: list[u8]) -> int:
    s = 0
    for i in range(len(a)): s += abs(int(a[i]) - int(b[i]))
    return s
def squares(a: list[u8], b: list[u8]) -> int:
    s = 0
    for i in range(len(a)):
        d = int(a[i]) - int(b[i])
        s += d * d
    return s
def grey(r: list[u8], g: list[u8], b: list[u8], out: list[u8]):
    for i in range(len(r)): out[i] = u8((77 * int(r[i]) + 150 * int(g[i]) + 29 * int(b[i])) // 256)
def clamped(a: list[i16], k: int, d: int, out: list[u8]):
    for i in range(len(a)): out[i] = u8(min(max(int(a[i]) * k // 64 + d, 0), 255))
def weighted(a: list[i16], k: int, d: int) -> int:                           # k and d may be anything
    s = 0
    for x in a: s += (int(x) * k + d) >> 3
    return s
def bits(a: list[u8], b: list[i8]) -> tuple[int, int, int]:
    x, y, z = 0, 1 << 50, -1
    for i in range(len(a)):
        x ^= int(a[i]) * 3 - int(b[i])
        y |= int(b[i])
        z &= int(a[i]) | 256
    return x, y, z
def positions(a: list[u8], k: int) -> list[int]: return [i * 3 - k for i in range(len(a)) if a[i] > 200]
def widened(a: list[u8]) -> list[int]: return [int(x) * int(x) - 100 for x in a]
def floats(a: list[i16], out: list[float]) -> float:
    t = 0.0
    for i in range(len(a)):
        out[i] = (int(a[i]) * 5 - i) / 8
        t += (int(a[i]) + i) * 0.5
    return t
def counted(a: list[u8], lo: int, hi: int) -> int:
    n = 0
    for x in a:
        if lo <= int(x) < hi: n += 1
    return n
def shifted(a: list[i32]) -> int:                                            # 32 bits are not enough
    s = 0
    for x in a: s += int(x) * 2 + 1
    return s
def index_too(a: list[u8], at: int) -> int:                                  # j is a place and a number
    s = 0
    for i in range(len(a) // 2 - at):
        j = at + 2 * i
        s += int(a[j]) * j
    return s
def blend(s: list[u8], d: list[u8], f: int, g: int) -> str:                  # whether all results fit is decided by f and g
    try:
        for i in range(len(s)): d[i] = u8((int(s[i]) * f + int(d[i]) * g) >> 8)
    except OverflowError: return f"overflow {sum([int(x) * (i % 9) for i, x in enumerate(d)])}"
    return str(sum([int(x) * (i % 9) for i, x in enumerate(d)]))
def full(s: list[u8], d: list[u8], h: list[u16]) -> tuple[int, int]:         # sums that stay at the end of the range
    t = 0
    for i in range(len(s)):
        a, b = int(s[i]), int(d[i])
        d[i] = u8(min(int(s[i]) + int(d[i]), 255))
        t += max(int(s[i]) - int(d[i]), 0) + max(a - b, 0)
        h[i] = u16(min(int(h[i]) + int(h[i]), 65535))
    return t, sum([int(x) * (i % 9) for i, x in enumerate(d)]) + sum([int(x) for x in h])
def skipping(d: list[u8], k: int) -> tuple[int, int, int]:                    # rounds that are skipped, in the end all of them
    low, high, last = 0, 0, 2 ** 40
    for x in d:
        if int(x) > k: continue
        last = int(x) * 3
        low += last
        high += low
    return low, high, last
def last_one(d: list[u8]) -> tuple[int, int]:
    s, v = 0, -2 ** 50
    for x in d:
        v = int(x) - 7
        s += v * v
    return s, v
def bytes_of(xs: list[float], fs: list[f32], out: list[u8], more: list[i16], k: int) -> str:
    try:
        for i in range(len(xs)):
            out[i] = u8(int(xs[i]))
            more[i] = i16(int(fs[i])) if k == 0 else i16(int(xs[i]) - k)
    except (OverflowError, ValueError) as e: return f"{type(e).__name__} {sum([int(x) * (i % 9) for i, x in enumerate(out)])} {sum([int(x) for x in more])}"
    return f"{sum([int(x) * (i % 9) for i, x in enumerate(out)])} {sum([int(x) for x in more])}"
def main():
    for at in (0, 200, 999):
        for v in (0.0, -0.75, -0.0, -1.0, 255.75, 256.0, 1e9, 2.0 ** 31, -3e9, 1e300, float("inf"), float("nan")):
            xs = [i % 250 + 0.25 for i in range(1000)]
            fs = [f32(x * 100) for x in xs]
            xs[at] = v
            print(bytes_of(xs, fs, [u8(0)] * 1000, [i16(0)] * 1000, 0), end="; ")
            fs[at] = f32(-32768.5 if v < 0 else 32768.0)
            print(bytes_of([1.5] * 1000, fs, [u8(0)] * 1000, [i16(0)] * 1000, 0), bytes_of(xs, fs, [u8(0)] * 1000, [i16(0)] * 1000, 32768))
    for n in (0, 1, 15, 16, 17, 40, 128, 255, 256, 257, 700, 4095, 5552, 8191, 8192, 9000, 20000):
        a, b = [u8(i * 7919 % 256) for i in range(n)], [u8(255 - i * i % 256) for i in range(n)]
        c, d = [i8(i * 31 % 256 - 128) for i in range(n)], [i16(i * 7919 % 65536 - 32768) for i in range(n)]
        print(n, checksum(a, 0, n), checksum(a, n // 3, n - n // 3), chain(a, 1, 0), chain(b, 2 ** 46, -2 ** 61), chain(a, -2 ** 45, 5), chain_before(d, 3, 4), two_chains(a, c), chain_read(b))
        g, h = [u8(0)] * n, [u8(9)] * n
        grey(a, b, a, g)
        print(distance(a, b), squares(a, b), sum([int(x) for x in g]), counted(a, 10, 90), counted(a, -2 ** 40, 2 ** 40), bits(a, c), skipping(a, 100), skipping(a, -1), last_one(b))
        for k, e in ((3, 4), (-70, 100), (2 ** 20, -5), (2 ** 30, 2 ** 30), (2 ** 33, 2 ** 40), (0, -2 ** 45)):
            clamped(d, k, e, h)
            print(sum([int(x) for x in h]), weighted(d, k, e), end=" ")
        f = [0.0] * n
        print(floats(d, f), sum(f) + 0.0, sum(widened(a)), len(positions(b, 5)), sum(positions(b, 2 ** 40)), index_too(a, 0) if n > 9 else 0, index_too(a, 3) if n > 9 else 0)
        print(shifted([i32(2 ** 31 - 1 - i) for i in range(n)]), shifted([i32(-2 ** 31 + i) for i in range(n)]))
        for f, g in ((100, 157), (256, 1), (257, 0), (258, 0), (-3, 4), (300, 300), (2 ** 40, 1), (-2 ** 62, 2 ** 62), (0, 0)): print(blend(a, b[:], f, g), end=" ")
        print(full(a, b[:], [u16(i * 91 % 65536) for i in range(n)]), full(b, b[:], [u16(40000)] * n))
        most = [u8(255)] * n                                                 # the largest sums
        print(checksum(most, 0, n), chain(most, 0, 0), squares(most, [u8(0)] * n), weighted([i16(-32768)] * n, 16383, -7))
main()
