# Rounds that write to places of their own, or only seem to
def f(x):
    n = 0
    for k in range(20): n += (x * k + 7) % 11
    return n
def smooth(a, b, w, h):
    for y in range(1, h - 1):
        for x in range(1, w - 1):
            i = y * w + x
            b[i] = (a[i - w] + a[i - 1] + 4 * a[i] + a[i + 1] + a[i + w]) // 8
def rows(a, b):
    h, w = len(a), len(a[0])
    for y in range(h):
        up, row, out = a[y - 1], a[y], b[y]
        for x in range(w): out[x] = up[x] * 2 + row[(x + 1) % w]
def shift(xs, by):
    for i in range(len(xs) - by): xs[i] = f(xs[i + by]) + 1
def shift_back(xs, by):
    for i in range(by, len(xs)): xs[i] = f(xs[i - by]) + 1
def spread(xs, step):
    for i in range(len(xs) // step): xs[i * step] += f(i)
def overlap(xs, step, wide):
    for i in range((len(xs) - wide) // step):
        for k in range(wide): xs[i * step + k] += f(i) + k
def corner(xs, n):
    for i in range(n):
        for j in range(i + 1): xs[i * n + j] = xs[i * n + j] * 3 + i - j
def backwards(xs):
    n = len(xs)
    for i in range(n): xs[n - 1 - i] = f(i) + xs[n - 1 - i]
def mirrored(xs):
    n = len(xs)
    for i in range(n): xs[n - 1 - i] = f(xs[i])
def negative(xs):
    for i in range(-3, len(xs) - 3): xs[i] = i * 10 + f(i)
def eliminate(a, n):
    for k in range(n - 1):
        for i in range(k + 1, n):
            q = a[i * n + k] / a[k * n + k]
            for j in range(k, n): a[i * n + j] -= q * a[k * n + j]
def eliminate_rows(a):
    n = len(a)
    for k in range(n - 1):
        for i in range(k + 1, n):
            q = a[i][k] / a[k][k]
            for j in range(k, n): a[i][j] -= q * a[k][j]
def too_far(xs, n):
    done = 0
    try:
        for i in range(n): xs[i] = f(i)
    except IndexError: done = -1
    return done
class P:
    def __init__(self, x, y):
        self.x = x
        self.y = y
        self.near = []
    def move(self, d):
        self.x += d
        self.y = self.y * 2 + self.x
    def far(self): return self.x + self.y
class Q(P):
    def move(self, d):
        self.x -= d
        self.near.append(d)
def move_all(ps):
    for p in ps: p.move(f(int(p.x)))
def pull(ps):
    for p in ps:
        s = 0
        for q in ps: s += q.x - p.x
        p.y += s
def chain(ps):
    for i in range(1, len(ps)): ps[i].x += f(int(ps[i - 1].x))
def main():
    w, h = 23, 17
    a = [f(i) for i in range(w * h)]
    b = [0] * (w * h)
    smooth(a, b, w, h)
    smooth(b, a, w, h)
    smooth(a, a, w, h)
    print(a, sum(b))
    g = [[f(x * y) for x in range(9)] for y in range(11)]
    o = [[0] * 9 for _ in range(11)]
    rows(g, o)
    print(o)
    rows(o, o)
    same = [[1] * 9] * 11
    rows(g, same)
    print(o, same)
    mixed = [g[0], o[1], g[2], g[0], o[3]]
    rows(mixed, g[:5])
    print(g)
    for by in range(0, 4):
        xs = [i * 3 % 17 for i in range(50)]
        shift(xs, by)
        shift_back(xs, by)
        print(xs)
    xs = [0] * 40
    for step in range(1, 5): spread(xs, step)
    print(xs)
    for step in range(1, 5):
        for wide in range(1, 5): overlap(xs, step, wide)
    print(xs)
    ys = list(range(64))
    corner(ys, 8)
    backwards(ys)
    mirrored(ys)
    negative(ys)
    print(ys)
    m = [float((i * 7 + 3) % 11 + (20 if i % 9 == 0 else 0)) for i in range(64)]
    r = [m[i * 8:i * 8 + 8] for i in range(8)]
    eliminate(m, 8)
    eliminate_rows(r)
    print(m)
    print(r[7], r[3])
    print(too_far(ys, 64), too_far(ys, 65), too_far(ys, 90), ys)
    ps = [Q(i, 1) if i % 3 == 0 else P(i, 2) for i in range(30)]
    move_all(ps)
    pull(ps)
    chain(ps)
    print([p.far() for p in ps], [p.near for p in ps])
    twice = ps[:10] + ps[5:12]
    move_all(twice)
    pull(twice)
    chain(twice)
    print([(p.x, p.y) for p in ps])
main()
