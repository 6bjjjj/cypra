# Matrix products and transposed copies in loops are compiled to special kernels: the results must have the same bits as ordinary loops.
# The function `off` is never the identity at compile time, so that the loops which use it are not recognised.
import sys
FLIP = len(sys.argv) > 99
def off(i: int) -> int: return i + 1 if FLIP else i

class Random:
    s: int = 7
    def next(self, n: int) -> int:
        self.s = (self.s * 1103515245 + 12345) % 2147483648
        return (self.s >> 8) % n
r = Random()
def numbers(n: int) -> list[float]: return [(r.next(2000) - 1000) / 77 for _ in range(n)]
def small(n: int) -> list[f32]: return [f32((r.next(2000) - 1000) / 77) for _ in range(n)]

def product(a, ao: int, w, wo: int, out, oo: int, n: int, k: int, m: int):
    for i in range(n):
        for j in range(k):
            x = a[ao + i * k + j]
            for c in range(m): out[oo + i * m + c] += x * w[wo + j * m + c]
def product_plain(a, ao: int, w, wo: int, out, oo: int, n: int, k: int, m: int):
    for i in range(n):
        for j in range(k):
            x = a[off(ao + i * k + j)]
            for c in range(m): out[off(oo + i * m + c)] += x * w[off(wo + j * m + c)]
def outer(a, d, grad, n: int, k: int, m: int):
    for i in range(n):
        for j in range(k):
            for c in range(m): grad[j * m + c] = grad[j * m + c] + d[i * m + c] * a[i * k + j]
def outer_plain(a, d, grad, n: int, k: int, m: int):
    for i in range(n):
        for j in range(k):
            for c in range(m): grad[off(j * m + c)] = grad[j * m + c] + d[off(i * m + c)] * a[i * k + j]
def book(a, b, c, n: int, k: int, m: int) -> (int, int):
    for i in range(n):
        for j in range(m):
            s = 0.5
            for l in range(k): s += a[i * k + l] * b[l * m + j]
            c[i * m + j] = s
    return (n, m)
def book_plain(a, b, c, n: int, k: int, m: int):
    for i in range(n):
        for j in range(m):
            s = 0.5
            for l in range(k): s += a[off(i * k + l)] * b[l * m + j]
            c[off(i * m + j)] = s
def turn(w, out, k: int, m: int):
    for i in range(k):
        for j in range(m): out[j * k + i] = w[i * m + j]
def turn_plain(w, out, k: int, m: int):
    for i in range(k):
        for j in range(m): out[off(j * k + i)] = w[i * m + j]

def main():
    bad = 0
    for t in range(150):
        n, k, m = r.next(24) + 1, r.next(300 if t % 9 == 0 else 40) + 1, r.next(500 if t % 7 == 0 else 90) + 1
        a, w, d = numbers(n * k + 5), numbers(k * m + 3), numbers(n * m)
        x, z = numbers(n * m + 2), [0.0]
        z = x[:]
        product(a, 5, w, 3, x, 2, n, k, m)
        product_plain(a, 5, w, 3, z, 2, n, k, m)
        if x != z: bad += 1
        g = w[:]
        h = w[:]
        outer(a, d, g, n, k, m)
        outer_plain(a, d, h, n, k, m)
        if g != h: bad += 1
        book(a, w, x, n, k, m)
        book_plain(a, w, z, n, k, m)
        if x != z: bad += 1
        u, v = [0.0] * (k * m), [0.0] * (k * m)
        turn(w, u, k, m)
        turn_plain(w, v, k, m)
        if u != v: bad += 1
        fa, fw, fx = small(n * k), small(k * m), small(n * m)
        fz = fx[:]
        product(fa, 0, fw, 0, fx, 0, n, k, m)
        product_plain(fa, 0, fw, 0, fz, 0, n, k, m)
        if fx != fz: bad += 1
    print("different results:", bad)

    # big enough for all cores
    n = 260
    a, w, x = numbers(n * n), numbers(n * n), numbers(n * n)
    z = x[:]
    product(a, 0, w, 0, x, 0, n, n, n)
    product_plain(a, 0, w, 0, z, 0, n, n, n)
    print("large:", x == z)

    # lists that overlap: the loops must read what they have just written
    for shift in [0, 1, 40]:
        x = [v * 0.01 for v in numbers(4000)]
        z = x[:]
        product(x, 0, x, 40, x, shift, 20, 20, 40)
        product_plain(z, 0, z, 40, z, shift, 20, 20, 40)
        x2, z2 = x[:], x[:]
        turn(x2, x2, 30, 40)
        turn_plain(z2, z2, 30, 40)
        print("overlapping:", str(x) == str(z), str(x2) == str(z2), any(v != 0 and v - v == 0 for v in x))     # nan is not equal to itself

    # an index outside: the same elements are written before the error
    w = numbers(20 * 40 - 1)
    x = numbers(20 * 40)
    z = x[:]
    for f in [0, 1]:
        try:
            if f == 0: product(numbers(400)[:0] + [1.5] * 400, 0, w, 0, x, 0, 20, 20, 40)
            else: product_plain([1.5] * 400, 0, w, 0, z, 0, 20, 20, 40)
        except IndexError as e: print(e)
    print("up to the error:", x == z)

    # infinities and nan, and variables after the loops
    a, w = [1.0, float("inf")] * 50, [0.0, 2.0] * 500
    x = [0.0] * 100
    i = j = c = 0
    s = 0.0
    for i in range(10):
        for j in range(10):
            s = a[i * 10 + j]
            for c in range(100): x[c] += s * w[j * 100 + c]
    print(i, j, c, s, str(x[0]), x[1])
main()
