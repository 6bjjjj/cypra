# What the rule for remainders of a counter (cgen/remainders.rs) must not take for granted: two names of one object or list, divisors that the loop changes or that
# are too large, missing objects, errors in the first round, generators, closures, recursion, several names of one counter, floats
class Box:
    x: int
    y: int
    a: list[int]
    def __init__(self, x: int, y: int):
        self.x = x; self.y = y; self.a = [x, y, 3]
    def __enter__(self): return self
    def __exit__(self, a, b, c): self.y += 1000
    def me(self, n: int):
        for j in range(n): self.x += j % self.y
        for j in range(n): self.y += j % self.y
        for j in range(n): self.a[1] += (j - self.x) % 9 - self.y % 5
        for j in range(n): self.a[self.y % 3] += j % 11
        return self.x, self.y, self.a
class Sub(Box):
    z: int
    def __init__(self, x: int):
        super().__init__(x, 7)
        self.z = 3
    def me2(self, n: int):
        for j in range(n): self.z -= (j + self.z) % self.x
        for j in range(n):
            self.x += j % 3
            self.z += j % self.y
        return self.x, self.y, self.z

G = 5
U = 7
def glob(n: int):
    global G
    for j in range(n): G += j % U
    s = 0
    for j in range(n): s += (j + G) % U
    return G, s

def alias(p: Box, q: Box, n: int):
    for j in range(n): p.x += j % q.x
    for j in range(n): p.x += j % q.y
    for j in range(n):
        p.x += j % 5
        q.x -= j % 7
    for j in range(n):
        p.x += j % 5
        q.y -= j % p.x
    return p.x, p.y, q.x, q.y

def lists(a: list[int], b: list[int], n: int, i: int, u: int):
    for j in range(n): a[i] += j % u
    for j in range(n): a[-1] -= j % u + 1
    for j in range(n): a[0] += j % b[0]
    for j in range(n): a[1] += j % a[0]
    for j in range(n): a[j % 3] += j % u
    for j in range(n):
        a[0] += j % u
        b[0] += j % u * 2
    k = 0
    for j in range(n):
        k += j % 2
        a[k % 3] += j % 3
    for j in range(n):
        a[k % len(a)] += j % 3
    return a, b, k

def outside(a: list[int], n: int, i: int):
    try:
        for j in range(n): a[i] += j % 7
    except IndexError: print("index", i, n)
    return a

def maybe(p: Box | None, n: int):
    s = 0
    if p is not None:
        for j in range(n): s += j % p.y
        for j in range(n): p.x += j % p.y
        return s, p.x
    return s, -1

def zero(n: int, u: int):
    s = 1; j = -5
    try:
        for j in range(n): s += j % u
    except ZeroDivisionError: s += 100
    finally: s += 1000
    return s, j

def shadow(n: int, u: int):
    s = 0; j = 77; t = 9
    for j in range(3):
        for j in range(n): s += j % u
        s += j * 1000
    for i in range(4):
        s += t
        for j in range(i, n):
            t = (j + i) % u
            s += t
    return s, j, t

def carry(n: int, u: int):
    s = 0; t = 5; x = 0; y = 0
    for j in range(n):
        s += t % u
        t = j
    for j in range(n):
        x = j + 3
        y = x % u
        x = y - 1
        s += x
    for j in range(n):
        t = s
        s += j % u
    for j in range(n):
        s += j % u
        t = s
    for j in range(n):
        s += j % u
        s -= j % 3
    for j in range(n):
        s = s + j % u - j % 3 + (s - s)
    for j in range(n):
        s = j % u - s
    return s, t, x, y

def bound(n: int, u: int):
    s = 0
    for j in range(n):
        n += j % 3
        s += j % u
    for j in range(u, n + u):
        u += j % 2
        s += j % 5
    return s, n, u

def clos(n: int, u: int):
    s = 0
    get = lambda: s
    for j in range(n): s += j % u
    a = get()
    def add(m: int):
        nonlocal s
        for j in range(m): s += j % u
        return s
    b = add(n); u = 3; c = add(n)
    f = lambda m, w=5: sum(j % w for j in range(m)) + u
    return a, b, c, f(n), f(n, 2), get()

def gen(n: int, u: int):
    s = 0
    for k in range(3):
        for j in range(n): s += j % u
        yield s
        yield sum(j % (u + k) for j in range(n))
    for j in range(n):
        s += j % u
        if j % 500 == 0: yield s

def early(n: int, u: int):
    s = 0
    for i in range(10):
        for j in range(n): s += j % u
        if s > 1000: break
    else: s = -s
    for j in range(n):
        s += j % u
        if s > 5000: return s, j
    for j in range(n): s += j % u
    else: s += 1
    for j in range(n):
        s += j % u
        continue
    return s, -1

def deep(d: int, n: int, u: int) -> int:
    s = 0
    if d > 0: s = deep(d - 1, n, u)
    for j in range(n): s += j % u + d
    return s + (deep(d - 2, n, u) if d > 1 else 0)

def floats(n: int, u: int, s: float):
    t = s
    for j in range(n): s += j % u
    for j in range(n): t += float(j % u) * 0.1
    z = -0.0
    for j in range(n): z += j % 1
    w = 0.0
    for j in range(n): w += j % 2.5
    return s, t, z, w

def forms(n: int, u: int, k: int):
    r = [sum(j % w for j in range(n)) for w in range(1, 5)]
    d = {w: sum(j % w for j in range(k, n)) for w in [2, 3, u]}
    x = sum(j % u for j in range(n)) if n > 5 else sum(j % 3 for j in range(9))
    y = sum((j % u for j in range(n)), 10) + sum(sum(j % u for j in range(m)) for m in range(250, 262))
    z = max(sum(j % u for j in range(n)), sum(-j % u for j in range(n)))
    q = sum(j % u for j in range(n)) > 10 and sum(j % 2 for j in range(n)) > 3 or n == 0
    o = sum(j % u for j in range(n, 0, -1)) + sum(j % u for j in range(0, n, 3)) + sum(j % u for j in reversed(range(n)))
    c = sum(1 for j in range(n) if j % u == 1) + sum(j % 3 == 0 for j in range(n))
    m = sum(j % u for i in range(3) for j in range(n)) + sum(i % u + j % 2 for i in range(20) for j in range(i, n))
    return r, d, x, y, z, q, o, c, m, f"é{sum(j % u for j in range(n))}ß"

def signs(lo: int, hi: int, u: int, k: int):
    a = 0; b = 0; c = 0; d = 0; e = 0
    for j in range(lo, hi): a += -j % u
    for j in range(lo, hi): b -= -(j % u) * 3 - 2 * (k - 2 * j) % u
    for j in range(lo, hi): c += (-7 * j + k) % u - (j * -1) % (u + 2)
    for j in range(lo, hi): d += (j - k) % 97 * -5 + (j % 97 - 48) * 2
    for j in range(lo, hi): e += 0 * (j % u) + (0 * j + k) % u + (j - j) % 3 + (j + j) % u
    return a, b, c, d, e

def big(lo: int, n: int, u: int):
    s = 0; t = 0
    for j in range(lo, lo + n): s += j % u
    for j in range(lo, lo + n): t += (j & 1023) % u
    return s, t

def closed(n: int, u: int):
    s = 0
    for j in range(n): s += j % u
    q, r = divmod(n, u)
    return s, s == q * (u * (u - 1) // 2) + r * (r - 1) // 2

def work(b: Box, n: int, u: int):
    for j in range(n): b.x += j % u
    s = 0
    for j in range(n): s += j % b.y
    return b.x + s

def grid(n: int, m: int, u: int):
    g = [[0] * m for _ in range(4)]
    for i in range(4):
        for k in range(m):
            for j in range(n): g[i][k] += (j + i * k) % u
        row = g[i]
        for j in range(n): row[0] -= j % (i + 1)
    s = 0
    for i in range(4):
        for k in range(m): s += k % 3 * g[i][k]
    t = 0
    for i in range(n): t += i % u + n % 7
    return g, s, t

def main():
    for n in [0, 1, 64, 257, 320, 577, 1025]:
        for u in [1, 3, 101, 5000, 1 << 40]:
            b = Box(n, u)
            print(n, u, b.me(n), Sub(4).me(n), Sub(9).me2(n), glob(n))
            print(alias(b, b, n), alias(Box(3, u), Box(4, u), n), alias(b, Box(8, 9), n))
            l = [5, 6, 7]
            print(lists(l, l, n, 1, u), lists([1, 2, 3], [4, 5], n, -2, u))
            for i in [0, 2, 3, -3, -4]: print(outside([1, 2, 3], n, i))
            print(maybe(None, n), maybe(b, n), zero(n, u), zero(n, 0), shadow(n, u), carry(n, u))
            if n < 600: print(bound(n, u))
            print(clos(n, u), list(gen(n, u)), early(n, u), deep(4, n, u))
            for f in [0.5, -0.0, float("inf"), float("nan"), 1e300]: print(floats(n, u, f))
            print(forms(n, u, 4), grid(n, 3, u))
            with Box(1, u) as w:
                for j in range(n): w.x += j % w.y
            print(w.x, w.y, work(Box(3, u), n, u))
    for lo, hi in [(-3000, 10), (-1, 1000), (-600, 0), (1 << 31, (1 << 31) + 700), ((1 << 32) - 300, (1 << 32) + 300), ((1 << 50) - 700, (1 << 50) + 1), ((1 << 50) - 700, (1 << 50) + 2), (-(1 << 50), -(1 << 50) + 600), (-(1 << 50) - 1, -(1 << 50) + 600)]:
        for u in [1, 2, 63, 65, 9999, 33554430, 33554431, 33554432, 33554433, 1 << 40, -1, -4, -77]:
            for k in [0, 1, -1, 33554432, -33554432, 33554433, 1 << 40]: print(lo, hi, u, k, signs(lo, hi, u, k))
    for n in [(1 << 20) + 65]:
        for u in [1, 37, 1048576, 33554432, 33554431]: print(closed(n, u))
main()
