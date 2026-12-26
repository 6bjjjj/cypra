# Few turns side by side, when two names hold one list of structs: what a round stores into one of them, it reads in the other (cgen/apart.rs, single_numbers)
struct P:
    x: float
    y: float
struct S:
    x: f32
    y: f32
# the stores into x and y of the same element lie apart
def crossed(a: list[P], c: list[P], x: list[float], y: list[float]):
    for k in range(8):
        t = x[k] / y[k]
        a[k].x = t + 1.0
        c[k].x = t + 2.0
        c[k].y = t + 3.0
        a[k].y = t + 4.0
def crossed32(a: list[S], c: list[S], x: list[float], y: list[float]):
    for k in range(16):
        t = x[k] / y[k]
        a[k].x = f32(t + 1.0)
        c[k].x = f32(t + 2.0)
        c[k].y = f32(t + 3.0)
        a[k].y = f32(t + 4.0)
# y is read behind the store into y, x in front of it
def behind(a: list[P], c: list[P], x: list[float], y: list[float]):
    for k in range(8):
        t = x[k] / y[k]
        u = c[k].x
        a[k].y = t
        a[k].x = t * 2.0
        w = c[k].y
        c[k].x = u + w
        a[k].y = u - w
# whole elements are copied between the stores of their parts: with ivdep GCC 13 gave wrong numbers for `parts` and `halves`
struct Q:
    x: float
    y: float
    z: float
    w: float
def parts(a: list[Q], b: list[Q], c: list[Q], x: list[float], y: list[float]):
    for k in range(16):
        t = x[k] / y[k]
        v = x[k]
        c[k].x += a[k].z - v
        a[k].z = v * c[k].y + t
        b[k] = c[k]
def halves(a: list[S], b: list[S], c: list[S], x: list[float], y: list[float]):
    for k in range(31):
        t = x[k] / y[k]
        u = f32(t * 0.5)
        b[k] = c[k]
        a[k].y = b[k].y - u
        b[k].x = f32(4.0)
        c[k].y += c[k].x + u
        b[k].x += f32(9.0) + u
        b[k].y = c[k].x

# the same, one round after the other: the C compiler sees no loop with a division that it could divide into lanes
def slow_parts(a: list[Q], b: list[Q], c: list[Q], x: list[float], y: list[float]):
    k = 0
    while k < 16:
        t = x[k] / y[k]
        v = x[k]
        c[k].x += a[k].z - v
        a[k].z = v * c[k].y + t
        b[k] = c[k]
        k += 1
def slow_halves(a: list[S], b: list[S], c: list[S], x: list[float], y: list[float]):
    k = 0
    while k < 31:
        t = x[k] / y[k]
        u = f32(t * 0.5)
        b[k] = c[k]
        a[k].y = b[k].y - u
        b[k].x = f32(4.0)
        c[k].y += c[k].x + u
        b[k].x += f32(9.0) + u
        b[k].y = c[k].x
        k += 1

def ps(n: int, s: float) -> list[P]: return [P(k + s, k * 2 - s) for k in range(n)]
def ss(n: int, s: float) -> list[S]: return [S(f32(k + s), f32(k * 2 - s)) for k in range(n)]
def qs(n: int, s: float) -> list[Q]: return [Q(k + s, k * 2 - s, k * 0.5 + s, k - 7.0) for k in range(n)]
def main():
    x, y = [k * 0.75 + 1.0 for k in range(64)], [3.0 / (k + 1.0) + 0.25 for k in range(64)]
    a, c = ps(8, 0.5), ps(8, 7.0)
    crossed(a, c, x, y); print(a[3], c[3], a[7], c[7])
    crossed(a, a, x, y); print(a[0], a[3], a[7], all([a[k] == P(x[k] / y[k] + 2.0, x[k] / y[k] + 4.0) for k in range(8)]))
    behind(a, c, x, y); print(a[2], c[2])
    a, c = ps(8, 0.5), ps(8, 0.5)
    behind(a, a, x, y)
    for k in range(8):
        t, u = x[k] / y[k], c[k].x
        c[k] = P(u + t, u - t)
    print(a[2], a == c)
    d = ss(16, 0.5)
    crossed32(d, d, x, y); print(d[1], all([d[k] == S(f32(x[k] / y[k] + 2.0), f32(x[k] / y[k] + 4.0)) for k in range(16)]))
    for w in range(8):
        l, m = [qs(16, 1.0), qs(16, 5.0), qs(16, -3.0)], [qs(16, 1.0), qs(16, 5.0), qs(16, -3.0)]
        i, j = w & 1, w >> 1
        parts(l[0], l[i], l[j % 3], x, y); slow_parts(m[0], m[i], m[j % 3], x, y)
        n, o = [ss(31, 1.0), ss(31, 5.0), ss(31, -3.0)], [ss(31, 1.0), ss(31, 5.0), ss(31, -3.0)]
        halves(n[0], n[i], n[j % 3], x, y); slow_halves(o[0], o[i], o[j % 3], x, y)
        print(i, j % 3, l == m, n == o)
main()
