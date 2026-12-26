# Expressions of whole arrays on the graphics card: a tree of operations is one loop (compiler/src/check/fuse_card.rs). Every result is compared, to the last bit, with the
# loop that a programmer writes for it, and errors with those of one operation after the other.
import gpu
import math
import random

gpu._all(True)          # also the short loops, for which the processor would be chosen

type Row = gpu.Array[f32]
random.seed(11)
N = 5000
def numbers(n: int, lo: float, hi: float) -> list[f32]: return [f32(random.uniform(lo, hi)) for i in range(n)]
x, y, z, w = gpu.array(numbers(N, -4, 4)), gpu.array(numbers(N, -4, 4)), gpu.array(numbers(N, 0.1, 9)), gpu.array(numbers(N, 0.5, 2))
p, q = gpu.array(numbers(3000, -2, 2)).reshape((50, 60)), gpu.array(numbers(3000, -2, 2)).reshape((50, 60))
short = gpu.array(numbers(7, 1, 2))
hole = gpu.array([f32(0) if i == 4321 else f32(1) for i in range(N)])

# How many loops does f start on the card? -1 without one
def starts(f) -> int:
    n = gpu._done()
    f()
    return gpu._done() - n if gpu.available() else -1
# (0: the driver did not take that loop, so the processor did it)
def one(f):
    n = starts(f)
    assert n < 2, f"{n} loops instead of one"
# On the card and on the processor
def both(f):
    old = gpu.use(True)
    f()
    gpu.use(False)
    f()
    gpu.use(old)
# Drivers of OpenGL decide themselves where a product and a sum are rounded once: there the last digits may differ. On the processor and on cards of NVIDIA nothing does
def exact() -> bool: return not gpu.available() or gpu._teams()
def alike(x: float, y: float) -> bool: return x == y or not exact() and abs(x - y) <= 1e-5 * max(1.0, abs(x), abs(y))
def equal(a, b):
    assert a.shape == b.shape
    v, w = a.ravel(), b.ravel()
    for i in range(len(v)): assert alike(float(v[i]), float(w[i])), f"element {i}: {v[i]} and {w[i]}"
# The error of f, also one that comes with the next look at the card
def error(f) -> str:
    try:
        f()
        gpu.sync()
        return "none"
    except Exception as e: return f"{type(e).__name__}: {e}"

# ---------------------------------------------------------------- the same as the loop that one writes

@gpu
def loop1(x: Row, z: Row, r: Row, a: f32, b: f32, c: f32):
    parallel for i in range(len(r)): r[i] = a * x[i] + b * z[i] - c
def check1():
    r = gpu.zeros(N)
    loop1(x, z, r, 1.5, 0.25, 3.0)
    equal(1.5 * x + 0.25 * z - 3.0, r)
test "a * x + b * z - c": both(check1)

@gpu
def loop2(x: Row, w: Row, z: Row, r: Row):
    parallel for i in range(len(r)): r[i] = gpu.exp(-(x[i] * x[i])) * w[i] + gpu.sqrt(z[i]) / w[i]
def check2():
    r = gpu.zeros(N)
    loop2(x, w, z, r)
    equal(gpu.exp(-(x * x)) * w + gpu.sqrt(z) / w, r)
test "functions, a sign and a division": both(check2)

@gpu
def loop3(p, q, r):
    h, w = p.shape
    parallel for i in range(h):
        for j in range(w): r[i, j] = abs(p[i, j] - q[i, j]) * 2 - gpu.sin(p[i, j]) + (1 - q[i, j])
def check3():
    r = gpu.zeros((50, 60))
    loop3(p, q, r)
    equal(abs(p - q) * 2 - gpu.sin(p) + (1 - q), r)
test "two dimensions": both(check3)

@gpu
def loop4(x: Row, y: Row, r: Row):
    parallel for i in range(len(r)): r[i] = x[i] ** 2 + y[i] ** 2
def check4():
    r = gpu.zeros(N)
    loop4(x, y, r)
    equal(x ** 2 + y ** 2, r)
    equal(x ** 2 + 0, x * x + 0)
    equal(x ** 2, gpu.map(lambda v: v * v, x))
test "a ** 2 is a * a": both(check4)

@gpu
def loop5(x: Row, y: Row, w: Row, r: Row, k: f32):
    parallel for i in range(len(r)):
        a = x[i] * 0.5
        b = max(a, y[i])
        r[i] = (b if b > k else -b) + min(x[i], w[i])
def check5():
    k = f32(0.75)
    r = gpu.zeros(N)
    loop5(x, y, w, r, k)
    equal(gpu.map(lambda b: b if b > k else -b, gpu.map2(lambda a, b: max(a, b), x * 0.5, y)) + gpu.map2(lambda a, b: min(a, b), x, w), r)
test "gpu.map and gpu.map2 with lambdas": both(check5)

@gpu
def total1(x: Row, y: Row) -> f32:
    s = f32(0)
    parallel for i in range(len(x)): s += (x[i] - y[i]) * (x[i] - y[i])
    return s
@gpu
def total2(x: Row, y: Row) -> f32:
    s = f32(0)
    parallel for i in range(len(x)): s += (x[i] * 2) * y[i]
    return s
def check6():
    s, t = float(total1(x, y)), float(total2(x, y))
    assert alike(float(((x - y) * (x - y)).sum()), s)
    assert alike(((x - y) ** 2).mean(), s / N)
    assert alike(float((x * 2) @ y), t) and alike(float(gpu.dot(x * 2, y)), t)
    assert alike(float((x - y) @ (x - y)), s)
test "sums": both(check6)

def check7():
    a, b, c = x.tolist(), y.tolist(), w.tolist()
    v = [a[i] - b[i] for i in range(N)]
    assert (x - y).min() == min(v) and (x - y).max() == max(v)
    e = gpu.array([f32(1), 2]) * 1e999
    assert (e + 1).min() == float("inf") and (e + 1).max() == float("inf") and (-e).max() == -float("inf")
    n = e - e
    assert (n + 1).min() != (n + 1).min()
    m = gpu.array([f32(5), 2, 9])
    u = gpu.array([f32(0), 1, 1])
    r = (m / gpu.map(lambda v: v if v > 0 else 1.0, u) + 0).min()
    assert r == 2
test "the smallest and the largest": both(check7)

def check8():
    a = x.copy()
    b = x.copy()
    a += y * 0.5
    r = x + y * 0.5
    equal(a, r)
    a *= a + a
    gpu.sync()
    equal(a, r * (r + r))
    b -= b * b
    equal(b, x - x * x)
    c = b
    b /= c * 0 + 2
    assert c is b or c.tolist() == b.tolist()
    d = x.copy()
    e = d                                   # two names for one array
    d += e * 2 + y
    equal(d, x + (x * 2 + y))
    h = [p.copy()]
    h[0] += q * p
    equal(h[0], p + q * p)
test "changes in place, also when the target is an operand": both(check8)

def check9():
    a = gpu.array([i32(i * 7 - 300) for i in range(200)])
    b = gpu.array([i32(i) for i in range(200)])
    r = (a * 3 - b) * b + 5
    assert r.tolist() == [i32(((i * 7 - 300) * 3 - i) * i + 5) for i in range(200)]
    assert (a + b * 2).sum() == sum([i * 9 - 300 for i in range(200)])
    h = b / 2 + b
    assert h.tolist() == [i / 2 + i for i in range(200)]
    f = gpu.array([0.1 * i for i in range(200)])
    g = (f * f + 1.0).tolist()
    for i in range(200): assert alike(g[i], 0.1 * i * (0.1 * i) + 1.0)
test "whole numbers and floats of 64 bits": both(check9)

# ---------------------------------------------------------------- how often the card is started

def square_of(a, b):
    d = a - b
    return (d * d).sum()
def length_of(a, b):
    d = a - b
    return d @ d
def ratio(x: Row, w: Row, y: Row) -> float: return (x / w + y).mean()
test "one start":
    if gpu.available():
        one(lambda: 1.5 * x + 0.25 * z - 3.0)
        one(lambda: gpu.exp(-(x * x)) * w)
        one(lambda: ((x - y) * (x - y)).sum())
        one(lambda: (x - y) @ (x - y))
        one(lambda: square_of(x, y))
        one(lambda: length_of(x, y))
        one(lambda: (x - y).max())
        one(lambda: ratio(x, w, y))
        one(lambda: x / 3 + y)
        one(lambda: x ** 2)
        rows = [x, y]
        k = 3.0
        one(lambda: rows[0] * 2 + rows[1] * math.sqrt(k))
        one(lambda: gpu.map2(lambda a, b: a if a > b else b, x * 0.5, y) * abs(k - 5))
        h = [x.copy()]
        def change(): h[0] += y * 0.5
        one(change)

test "an array that only the next statement uses":
    assert square_of(x, y) == ((x - y) * (x - y)).sum() and alike(float(length_of(x, y)), float(square_of(x, y)))
    assert error(lambda: square_of(x, short)) == "ValueError: operands could not be broadcast together with shapes (5000,) (7,)"

# ten arrays are too many for one loop
test "large expressions":
    v = [x, y, z, w]
    a, b, c, d = x * 1, y * 1, z * 1, w * 1
    e, f, g, h = x * 2, y * 2, z * 2, w * 2
    def all(): return x + y * z - w + a * b - c * d + e - f + g * h
    r = all().tolist()
    s = x + y * z
    s = s - w
    s = s + a * b
    s = s - c * d
    s = s + e
    s = s - f
    s = s + g * h
    k = s.tolist()
    for i in range(N): assert abs(r[i] - k[i]) <= 1e-4 * max(1, abs(k[i]))
    n = starts(lambda: all())
    assert n in (2, 3, -1), f"{n} loops"

# ---------------------------------------------------------------- errors

def mismatch(): return error(lambda: x * 2 + short - y)
def late_mismatch(): return error(lambda: (x + y) * w + short)
def in_place():
    h = [x.copy()]
    def change(): h[0] += y * short
    e = error(change)
    equal(h[0], x)
    return e
test "shapes that do not fit":
    for on in [True, False]:
        old = gpu.use(on)
        assert mismatch() == "ValueError: operands could not be broadcast together with shapes (5000,) (7,)"
        assert late_mismatch() == "ValueError: operands could not be broadcast together with shapes (5000,) (7,)"
        assert in_place() == "ValueError: operands could not be broadcast together with shapes (5000,) (7,)"
        assert error(lambda: (x * 2) @ short) == "ValueError: matmul: the last size of (5000,) and the first size of (7,) must be equal"
        assert error(lambda: (gpu.zeros(0) + 1).min()) == "ValueError: min() of an empty array"
        gpu.use(old)

big = gpu.array([i32(2000000000), 5, 6])
test "errors of the operations":
    for on in [True, False]:
        old = gpu.use(on)
        assert error(lambda: meet(x, hole, y)) == "ZeroDivisionError: float division by zero"
        equal(meet(x, w, y), x / w + y)
        assert error(lambda: (x / hole + y).sum()) == "ZeroDivisionError: float division by zero"
        assert error(lambda: (x + y) / 0) == "ZeroDivisionError: float division by zero"
        assert error(lambda: x % hole + y / hole) == "ZeroDivisionError: float modulo"
        assert error(lambda: big + big * 1) == "OverflowError: integer overflow"
        assert error(lambda: (big * 1 + 10000000000)) == "OverflowError: integer overflow"
        assert error(lambda: (big + 1).sum() + (big + 2).sum()) != "none"
        assert error(lambda: (x - 9) ** 0.5 * 2) == "ValueError: a negative number cannot be raised to a fractional power"
        gpu.use(old)
# the first error counts: here the processor finds the division first, and the card the shapes
def meet(a: Row, b: Row, c: Row) -> Row: return a / b + c
def two_errors() -> str: return error(lambda: meet(x, hole, short))
test "two errors":
    old = gpu.use(False)
    assert two_errors() == "ZeroDivisionError: float division by zero"
    gpu.use(old)

# An operation that fails must not have changed the target
def careful(y: Row, d) -> bool:
    a = x.copy()
    try:
        a += y / d
        gpu.sync()
    except ZeroDivisionError: pass
    return a.tolist() == x.tolist()
test "a target that must not change":
    old = gpu.use(False)
    assert careful(y, hole) and careful(y, 0) and careful(y, 0.0) and not careful(y, 2)
    gpu.use(old)

# ---------------------------------------------------------------- operands with effects

log: list[str] = []
def said(name: str, a: Row) -> Row:
    log.append(name)
    return a
def moved(a: Row) -> Row:
    log.append("moved")
    a += 1
    return a
test "operands are evaluated once and in order":
    log.clear()
    r = said("x", x) * 2 + said("y", y) - said("z", z)
    assert log == ["x", "y", "z"]
    equal(r, x * 2 + y - z)
    log.clear()
    a = x.copy()
    b = a * 2 + moved(a)                    # a * 2 is calculated before a changes
    assert log == ["moved"]
    equal(b, gpu.map(lambda v: v * 2 + (v + 1), x))
    c = gpu.array([f32(1), 2, 3])
    assert (2 * moved(c) + c * 1).tolist() == [6, 9, 12]
    rows = [x.copy()]
    rows[0] += said("y", y) * said("z", z)
    equal(rows[0], x + y * z)
    assert error(lambda: x * 2 + rows[1]) == "IndexError: list index out of range"

# A function that does more than calculate
count = gpu.zeros(1, i32)
def tally(v: f32) -> f32:
    count[0] += 1
    return v
test "functions with effects":
    count[0] = 0
    r = gpu.map(tally, x * 2) + y
    gpu.sync()
    assert int(count[0]) in (N, N + 1)
    equal(r, x * 2 + y)

# A table that is read and written: the values before the change count
test "a function that reads the target":
    a = gpu.array([f32(1), 2, 3])
    h = [a]
    h[0] += gpu.map(lambda v: v * a[0], gpu.array([f32(10), 20, 30]))
    assert a.tolist() == [11, 22, 33]

class Cloud:
    x: Row
    v: Row
    def step(self, dt: f32):
        self.x += self.v * dt
        self.v = self.v * 0.99 - self.x * dt
test "fields of objects":
    c = Cloud(gpu.array([f32(1), 2]), gpu.array([f32(4), 8]))
    for i in range(3): c.step(0.5)
    x0, v0 = [f32(1), 2], [f32(4), 8]
    for i in range(3):
        for k in range(2):
            x0[k] += v0[k] * 0.5
            v0[k] = v0[k] * 0.99 - x0[k] * 0.5
    for k in range(2): assert abs(c.x[k] - x0[k]) < 1e-5 and abs(c.v[k] - v0[k]) < 1e-5

test "empty arrays":
    e = gpu.zeros(0)
    assert (e * 2 + 1).tolist() == [] and (e * 2 + 1).sum() == 0
    assert error(lambda: (e * 2 + 1).mean()) == "ZeroDivisionError: float division by zero"
