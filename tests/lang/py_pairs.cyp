# Assignments of several names: all values are computed before the first name changes, targets are stored from left to right.
class Box:
    def __init__(self, v: int):
        self.v = v
        self.items = [v, v + 1, v + 2]
    def bump(self) -> int:
        self.v += 1
        return self.v

def swaps(a: int, b: int, c: int) -> list[int]:
    a, b = b, a
    a, b, c = c, a, b
    a, b = a + b, a - b
    b, a = a, b
    c, c = a, b
    return [a, b, c]

def places(xs: list[int]) -> list[int]:
    i = 0
    i, xs[i] = 2, 7            # i first, then the element 2
    xs[i], i = 9, 0            # the element 2 with the old i
    xs[0], xs[1] = xs[1], xs[0]
    i, j = i + 1, i
    xs[i], xs[j] = xs[j], xs[i]
    return xs + [i, j]

def walrus(n: int) -> list[int]:
    x = 1
    x, y = (x := x + n) + 1, x
    a, b = x, (x := y * 2)
    return [x, y, a, b]

def fib(n: int) -> int:
    a, b = 0, 1
    while a < n: a, b = b, a + b
    return a

def gcd(a: int, b: int) -> int:
    while b: a, b = b, a % b
    return a

def kinds(n: int):
    f, k = n, n / 2
    s, t = "a" * n, str(n)
    s, t = t + s, s
    xs, ys = [n], [n, n]
    xs, ys = ys, xs
    xs.append(5)
    p, q = (n, s), (t, n)
    (u, v), w = p, q[0]
    ((x, y), z), *rest = ((n, 1), 2), 3, 4
    return f, k, s, t, xs, ys, p, q, u, v, w, x, y, z, rest

def objects(n: int) -> list[int]:
    b = Box(n)
    old, new = b.v, b.bump()
    b.v, c = 50, b.v
    b.items[1], b.v = b.v, b.items[1]
    d, b = b, Box(0)
    return [old, new, c, d.v, b.v] + d.items

def handler(xs: list[int], k: int) -> list[int]:
    a, b = 1, 2
    p = (3, 4)
    try:
        a, b = 10, xs[k]
        p = (xs[0], xs[k + 1])
        a, b = b, a // (k - 1)
    except (IndexError, ZeroDivisionError) as e:
        return [a, b, p[0], p[1], 0]
    return [a, b, p[0], p[1], 1]

def tuples(n: int) -> int:
    p = (n, 1)
    total = 0
    for i in range(n):
        p = (p[1], p[0] + p[1] & 1023)
        if p[0] > p[1]: p = (p[1], p[0]) if i & 1 else (i, i)
        total += p[0] * 3 + p[1]
    q = p
    p = (0, 0)
    return total + q[0] + q[1] + p[0]

def later(n: int) -> list[int]:
    fs = []
    for i in range(n):
        a, b = i, i * i
        fs.append(lambda: a + b)
    a, b = b, a
    return [f() for f in fs] + [a, b]

def numbers():
    for i in range(3):
        a, b = yield_pair(i)
        yield a, b
        a, b = b, a
        yield a, b
def yield_pair(i: int):
    return i * 10, i - 1

def split(c: int): return c >> 16 & 255, c >> 8 & 255, c & 255
def back(r: int, g: int, b: int) -> int: return r << 16 | g << 8 | b
def moved(x: int, y: int, k: int):
    dx, dy = STEPS[k % 4]
    return x + dx, y + dy
STEPS = [(1, 0), (0, 1), (-1, 0), (0, -1)]

def limits(v) -> tuple[float, float]:
    if isinstance(v, (int, float)): return min(max(float(v), 0.0), 1.0), min(max(float(v), 0.0), 1.0)
    else: return min(max(float(v[0]), 0.0), 1.0), min(max(float(v[1]), 0.0), 1.0)
def twist(p: tuple[int, int], k: int): return p[1] + k, p[0] - k
class Volume:
    def __init__(self):
        self.left = self.right = 1.0
    def set(self, left, right=None):
        if right is None: self.left, self.right = limits(left)
        else: self.left, self.right = limits((float(left), right))
def given(n: int) -> list[int]:
    # the argument is a tuple, too; and calls in calls
    a, b = twist((n, n * 2), 3)
    c, d = twist(twist((a, b), a), b)
    e, f = twist(twist(twist((c, d), 1), 2), 3)
    p = twist((e, f), 5)
    q = (p[1], twist((p[0], a), b)[0])
    q = twist(q, q[0] & 7)
    for i in range(3): a, b = twist((b, a), i) if i != 1 else twist((a, q[1]), i)
    xs = [0, 0, 0]
    xs[0], xs[1] = twist((a, b), 1)
    return [a, b, c, d, e, f, p[0], p[1], q[0], q[1]] + xs
def colours(xs: list[int]) -> int:
    t = 0
    for c in xs:
        r, g, b = split(c)
        g, b = b, g
        t ^= back(r, g, b) * 31
    return t

def walk(cells: list[int], w: int, h: int) -> int:
    s = 0
    for y in range(h):
        for x in range(w):
            for dx, dy in ((1, 0), (0, 1), (-1, 0), (0, -1)):
                if 0 <= x + dx < w and 0 <= y + dy < h: s += cells[(y + dy) * w + x + dx] * (dx + 2 * dy + 5)
            for d in STEPS:
                nx, ny = x + d[0], y + d[1]
                if nx in range(w) and ny in range(h): s ^= cells[ny * w + nx] + d[0]
            nx, ny = moved(x, y, x + y)
            if 0 <= nx < w and 0 <= ny < h: s += cells[ny * w + nx]
    return s

def copy(dst: list[int], dw: int, src: list[int], w: int, h: int, x: int, y: int) -> str:
    try:
        for j in range(h):
            for i in range(w):
                s, k = src[j * w + i], (y + j) * dw + x + i
                dst[k] = dst[k] if s % 7 == 3 else s
    except IndexError:
        return f"stopped at {i} {j}"
    return "ok"

def choice(n: int) -> int:
    t = 0
    for i in range(n):
        lo, hi = (i, n) if i * 2 < n else (n, i)
        t += hi * 3 - lo
        match lo & 1, hi & 1:
            case 0, 0: t += 1
            case 0, x: t += 2 * x
            case x, y: t -= x + y
    return t

x, y = 1, 2
x, y = y, x + y
print(x, y)
for k in range(3): x, y = y, x + y
print(x, y)
print(swaps(1, 2, 3), places([0, 1, 2, 3]), walrus(5), fib(1000), gcd(1071, 462))
print(kinds(3))
print(objects(7))
for k in range(4): print(handler([5, 6, 7], k))
print(tuples(100), later(4), list(numbers()))
print(colours([i * 7919 % 16777216 for i in range(100)]), walk([i * 37 % 101 for i in range(42)], 7, 6))
for at in range(0, 9, 4):
    d = [0] * 60
    print(copy(d, 10, [i * 5 % 23 for i in range(12)], 4, 3, at, 2), d)
print(choice(50))
v = Volume()
v.set(1.0, 0.25)
print(v.left, v.right)
v.set(0.5)
print(v.left, v.right, given(7), given(-2))
