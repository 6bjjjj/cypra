# Every loop runs twice, on the graphics card and on the processor, and must give the same. Without a card both runs are on the processor.
import gpu
import math
import random

gpu._all(True)          # also the short loops, for which the processor would be chosen

def both(f):
    old = gpu.use(True)
    a = f()
    gpu.use(False)
    b = f()
    gpu.use(old)
    return (a, b)
def same(f):
    a, b = both(f)
    assert a == b
def near(f, eps: float = 1e-5):
    a, b = both(f)
    assert len(a) == len(b)
    for i in range(len(a)):
        x, y = float(a[i]), float(b[i])
        assert (x != x and y != y) or x == y or abs(x - y) <= eps * max(1.0, abs(x), abs(y)), f"element {i}: {x} on the card, {y} on the processor"

random.seed(7)
N = 1000
ints = [random.randint(-1000000, 1000000) for i in range(N)]
small = [i32(random.randint(-50, 50)) for i in range(N)]
bytes_ = [u8(random.randint(0, 255)) for i in range(N)]
words = [u32(random.randint(0, 4294967295)) for i in range(N)]
longs = [u64(random.randint(0, 9223372036854775807)) for i in range(N)]
xs = [f32(random.uniform(-10, 10)) for i in range(N)]
ys = [f32(random.uniform(0.01, 10)) for i in range(N)]
ds = [random.uniform(-10, 10) for i in range(N)]

# ---------------------------------------------------------------- numbers

@gpu
def whole(a: list[int], b: list[i32], out: list[int]):
    parallel for i in range(len(a)):
        x = a[i]
        y = int(b[i])
        d = y if y != 0 else 7
        r = x + y * 3 - (x - y) * 2
        r += x // d + x % d + (-x) // d + (-x) % d
        r ^= (x & 255) | (y << 3)
        r += (x >> 2) + ~y + abs(x) + min(x, y) + max(x, y) - divmod(x, d)[0]
        r += x * x // 1000
        out[i] = r
def run_whole():
    out = [0] * N
    whole(ints, small, out)
    return out
test "whole numbers": same(run_whole)

@gpu
def sized(a: list[u32], b: list[u8], c: list[u64], out: list[u32], out2: list[u64], out3: list[u8], out4: list[i16]):
    parallel for i in range(len(a)):
        x = a[i]
        out[i] = (x *% 2654435761 +% u32(b[i])) ^ (x >> 5) ^ (x << 7)
        out2[i] = (c[i] *% 6364136223846793005 +% 1442695040888963407) ^ (c[i] >> 33) ^ u64(x)
        out3[i] = b[i] *% 3 +% 200
        out4[i] = i16(int(b[i]) * 100 - 12000)
def run_sized():
    a, b, c, d = [u32(0)] * N, [u64(0)] * N, [u8(0)] * N, [i16(0)] * N
    sized(words, bytes_, longs, a, b, c, d)
    return (a, b, c, d)
test "sized numbers and wrapping": same(run_sized)

@gpu
def bits(a: list[u64], b: list[int], out: list[int]):
    parallel for i in range(len(a)):
        out[i] = a[i].bit_count() * 1000000 + a[i].bit_length() * 1000 + b[i].bit_count() * 100 + b[i].bit_length()
def run_bits():
    out = [0] * N
    bits(longs, ints, out)
    return out
test "bits": same(run_bits)

@gpu
def floats(a: list[f32], b: list[f32], out: list[f32]):
    parallel for i in range(len(a)):
        x, y = a[i], b[i]
        r = x * y + x / y - 0.5 * (x - y)
        r += x % y + x // y + min(x, y) + max(x, 0.25) + abs(x) + -y
        r += x ** 2 + y ** 0.5 + y ** 1.5 + y ** -2 + x ** 3
        r += f32(int(x * 10)) + f32(round(x)) + f32(math.floor(x)) + f32(math.ceil(y)) + f32(math.trunc(x))
        out[i] = r if x > y or x < -5 else r * 0.5
def run_floats():
    out = [f32(0)] * N
    floats(xs, ys, out)
    return out
test "f32": near(run_floats, 2e-5)

@gpu
def functions(a: list[f32], b: list[f32], out: list[f32]):
    parallel for i in range(len(a)):
        x, y = a[i], b[i]
        k = i % 24
        r = f32(0)
        if k == 0: r = f32(math.sin(x))
        elif k == 1: r = f32(math.cos(x))
        elif k == 2: r = f32(math.tan(x * 0.1))
        elif k == 3: r = f32(math.asin(x * 0.09))
        elif k == 4: r = f32(math.acos(x * 0.09))
        elif k == 5: r = f32(math.atan(x))
        elif k == 6: r = f32(math.atan2(x, y))
        elif k == 7: r = f32(math.sinh(x * 0.3))
        elif k == 8: r = f32(math.cosh(x * 0.3))
        elif k == 9: r = f32(math.tanh(x))
        elif k == 10: r = f32(math.exp(x * 0.5))
        elif k == 11: r = f32(math.log(y))
        elif k == 12: r = f32(math.log2(y))
        elif k == 13: r = f32(math.log10(y))
        elif k == 14: r = f32(math.sqrt(y))
        elif k == 15: r = f32(math.hypot(x, y))
        elif k == 16: r = f32(math.cbrt(x))
        elif k == 17: r = f32(math.copysign(y, x))
        elif k == 18: r = f32(math.expm1(x * 0.01))
        elif k == 19: r = f32(math.log1p(y * 0.01))
        elif k == 20: r = f32(math.exp2(x * 0.5))
        elif k == 21: r = f32(math.asinh(x))
        elif k == 22: r = f32(math.degrees(x))
        else: r = f32(math.atanh(x * 0.09))
        out[i] = r
def run_functions():
    out = [f32(0)] * N
    functions(xs, ys, out)
    return out
# (a processor that plays the card has shorter formulas for logarithms and powers)
test "mathematical functions with f32": near(run_functions, 1e-3 if "llvmpipe" in gpu.name() else 1e-4)

@gpu
def doubles(a: list[float], out: list[float]):
    parallel for i in range(len(a)):
        x = a[i]
        y = abs(x) + 0.001
        k = i % 22
        r = 0.0
        if k == 0: r = math.sin(x)
        elif k == 1: r = math.cos(x * 7)
        elif k == 2: r = math.tan(x * 0.1)
        elif k == 3: r = math.asin(x * 0.09)
        elif k == 4: r = math.acos(x * 0.09)
        elif k == 5: r = math.atan(x)
        elif k == 6: r = math.atan2(x, 3.0) + math.atan2(2.0, x)
        elif k == 7: r = math.sinh(x)
        elif k == 8: r = math.cosh(x)
        elif k == 9: r = math.tanh(x)
        elif k == 10: r = math.exp(x)
        elif k == 11: r = math.log(y)
        elif k == 12: r = math.log2(y) + math.log10(y)
        elif k == 13: r = math.sqrt(y)
        elif k == 14: r = y ** 2.7
        elif k == 15: r = math.cbrt(x)
        elif k == 16: r = math.expm1(x * 0.01) + math.log1p(y)
        elif k == 17: r = math.asinh(x) + math.acosh(y + 1)
        elif k == 18: r = math.atanh(x * 0.09)
        elif k == 19: r = x % 3.0 + x // 0.7
        elif k == 20: r = math.fmod(x, 1.3)
        else: r = x / 3 - x * x * x
        out[i] = r
def run_doubles():
    out = [0.0] * N
    doubles(ds, out)
    return out
test "mathematical functions with float": near(run_doubles, 1e-13)

# ---------------------------------------------------------------- structs, functions, control flow

struct V3:
    x: f32
    y: f32
    z: f32
    def __add__(self, o: V3) -> V3: return V3(self.x + o.x, self.y + o.y, self.z + o.z)
    def __sub__(self, o: V3) -> V3: return V3(self.x - o.x, self.y - o.y, self.z - o.z)
    def scaled(self, k: f32) -> V3: return V3(self.x * k, self.y * k, self.z * k)
    def dot(self, o: V3) -> f32: return self.x * o.x + self.y * o.y + self.z * o.z
    def turn(self):
        self.x, self.y = -self.y, self.x
struct Ball:
    pos: V3
    speed: V3
    kind: u8
    alive: bool
    mass: float
    def step(self, dt: f32):
        self.pos = self.pos + self.speed.scaled(dt)
        if self.pos.y < 0:
            self.pos.y = -self.pos.y
            self.speed.y *= -0.5
        if self.kind == 3: self.alive = False
        self.mass += 1
struct World:
    gravity: V3
    dt: f32
    limit: int

@gpu
def move(balls: list[Ball], w: World):
    parallel for i in range(len(balls)):
        b = balls[i]
        b.speed = b.speed + w.gravity.scaled(w.dt)
        b.pos.turn()
        balls[i] = b
        balls[i].step(w.dt)
        if i % w.limit == 0: balls[i].kind += 1
def run_move():
    balls = [Ball(V3(xs[i], ys[i], xs[N - 1 - i]), V3(ys[i], xs[i], 1), u8(i % 5), i % 3 == 0, ds[i]) for i in range(N)]
    move(balls, World(V3(0, -9.5, 0), 0.25, 7))
    return balls
test "structs, methods that change them, small fields": same(run_move)

def early(x: int, y: int) -> int:
    if x < 0: return -1
    if x % 3 == 0:
        if y > 10: return y * 2
        return y
    for k in range(5):
        if k * x > 40: return k
        if (k + x) % 7 == 0: break
    else:
        return 1000 + x
    return x + 5
def collatz(n: int) -> int:
    k = 0
    while n != 1:
        if n % 2 == 0: n //= 2
        else: n = 3 * n + 1
        k += 1
        if k > 200: return -1
    return k
def third(t: (int, int, bool)) -> int:
    a, b, c = t
    return a - b if c else a + b
def find(x: int) -> int?:
    if x % 4 == 0: return x // 4
    return None

@gpu
def flow(a: list[i32], out: list[int]):
    k = 3
    add = lambda x, y=5: x * k + y
    parallel for i in range(len(a)):
        x = int(a[i])
        r = early(x, i % 20) + collatz(i % 50 + 1) * 10000
        r += third((x, i, i % 2 == 0))
        f = find(x)
        if f is not None: r += f * 7
        r += find(x + 1) ?? 3
        r += add(x) + add(x, 1)
        s = 0
        for j in range(10, 0, -3):
            if j == 4: continue
            s += j * x
        for j, v in enumerate([3, 1, 4, 1, 5]): s += j * v
        for p, q in zip([1, 2, 3], range(x, x + 9)): s -= p * q
        match i % 4:
            case 0: s += 1
            case 1 | 2: s += 2
            case n if n > 5: s = 0
            case _: s *= 2
        out[i] = r + s
def run_flow():
    out = [0] * N
    flow(small, out)
    return out
test "functions, early returns, loops, match, optionals, lambdas": same(run_flow)

@gpu
def scratch(a: list[i32], out: list[int]):
    weights = [1, 4, 6, 4, 1]
    parallel for i in range(len(a)):
        stack = [0] * 16
        n = 0
        x = int(a[i]) + 60
        while x > 0:
            stack[n] = x % 3
            x //= 3
            n += 1
        s = 0
        while n > 0:
            n -= 1
            s = s * 10 + stack[n]
        for d in range(-2, 3): s += weights[d + 2] * int(a[(i + d) % len(a)])
        ps = [V3(1, 2, 3), V3(4, 5, 6)]
        ps[i % 2].y += 10
        out[i] = s + int(ps[1].y + ps[0].y * 100)
def run_scratch():
    out = [0] * N
    scratch(small, out)
    return out
test "small lists inside of an iteration": same(run_scratch)

WEIGHTS = [1, 4, 6, 4, 1]
SIDES = [V3(1, 0, 0), V3(-1, 0, 0), V3(0, 2.5, 0), V3(0, -2.5, 0)]
CHANGED = [1, 2, 3]
@gpu
def tables(a: list[i32], out: list[f32]):
    steps = [0.5, 0.25, 0.125]
    kinds = [(1, True), (2, False)]
    CHANGED[1] = 20
    parallel for i in range(len(a)):
        s = f32(0)
        for d in range(5): s += f32(WEIGHTS[d]) * f32(a[(i + d) % len(a)])
        for v in SIDES: s += v.y * f32(i)
        s += (SIDES[i % 4] + SIDES[2]).dot(V3(1, 2, 3)) * f32(steps[i % 3]) + f32(CHANGED[i % 3])
        k, on = kinds[i % 2]
        if on: s += f32(k * len(steps))
        out[i] = s
def run_tables():
    out = [f32(0)] * N
    tables(small, out)
    return out
test "lists of constants": same(run_tables)

@gpu
def again(a: list[i32], out: list[int], h: int, w: int):
    parallel for y in range(h):
        for x in range(w):
            s = 0
            for p in range(3): s += int(a[(y + p) % h * w + x])
            for p in range(2):
                for q in range(p, 4): s += p * 10 + q
            last = 0
            for p in range(1000000000):
                last = p
                if p * p > x + 50: break
            s += last
            q = (y + h - 1) % h
            out[y * w + x] = s + int(a[q * w + (x + w - 1) % w]) + int(a[(y - 1) % h * w + (x + 1) % w])
def run_again():
    out = [0] * N
    again(small, out, 25, 40)
    return out
test "names that are used again, loops that end early, neighbours around the edge": same(run_again)

@gpu
def endless(a: list[int], n: int):
    parallel for i in range(len(a)):
        k = 0
        while k < n and a[i] >= 0: k += 1
        a[i] = k
test "a loop that makes too many rounds is an error":
    n = gpu._done()
    a = [0] * 4
    endless(a, 1000)
    assert a == [1000] * 4
    if gpu._done() > n:                 # not on a card without 64 bits, or one that could not be stopped: there it would really have no end
        try:
            endless(a, 1 << 40)
            assert False
        except RuntimeError as e: assert "rounds" in e.message

# ---------------------------------------------------------------- results of whole loops

@gpu
def totals(a: list[int], b: list[f32], c: list[u32]):
    s = 100
    lo = 1 << 40
    hi: i32 = -5
    f = f32(0)
    x: u32 = 0
    any_, all_ = False, True
    top = -1.5
    parallel for i in range(len(a)):
        s += a[i]
        lo = min(lo, a[i])
        hi = max(hi, i32(a[i] // 1000))
        f += b[i] * 0.125
        x ^= c[i]
        any_ |= a[i] == 77
        all_ &= a[i] < 2000000
        top = max(top, float(b[i]))
    return (s, lo, hi, x, any_, all_, top, round(float(f), 2))
test "sums, minima and the like": same(lambda: totals(ints, xs, words))
test "a loop without iterations": same(lambda: totals([], [], []))

@gpu
def histogram(a: list[u8], count: list[int], weight: list[f32], most: list[i32], small_: list[u8]):
    parallel for i in range(len(a)):
        k = int(a[i]) % 16
        count[k] += 1
        weight[k] += 0.25
        most[k] = max(most[k], i32(i))
        small_[k] |= u8(1 << (i % 8))
def run_histogram():
    c, w, m, s = [0] * 16, [f32(0)] * 16, [i32(-1)] * 16, [u8(0)] * 16
    histogram(bytes_, c, w, m, s)
    return (c, w, m, s)
test "several iterations add to one element": same(run_histogram)

@gpu
def numbers(a: list[i32], out: list[i32], count: list[u32]):
    parallel for i in range(len(a)):
        if a[i] > 0:
            k = gpu.fetch_add(count, 0, 1)
            out[int(k)] = a[i]
def run_numbers():
    out, n = [i32(0)] * N, [u32(0)]
    numbers(small, out, n)
    return (sorted(out), n)
test "a place in a list for each": same(run_numbers)

# ---------------------------------------------------------------- pictures

@gpu
def blur(src: gpu.Array2[f32], dst: gpu.Array2[f32]):
    h, w = src.shape
    parallel for y in range(h):
        for x in range(w):
            s = f32(0)
            for dy in range(-1, 2):
                for dx in range(-1, 2):
                    s += src[min(max(y + dy, 0), h - 1), min(max(x + dx, 0), w - 1)]
            dst[y, x] = s / 9
def run_blur():
    a = gpu.array([[f32((x * 7 + y * 13) % 31) for x in range(50)] for y in range(37)])
    b = gpu.zeros_like(a)
    for k in range(4):
        blur(a, b)
        a, b = b, a
    return a.ravel()
test "blur of an array with two dimensions": near(run_blur)

@gpu
def life(old: list[u8], new: list[u8], w: int, h: int):
    parallel for y in range(h):
        for x in range(w):
            n = 0
            for dy in range(-1, 2):
                for dx in range(-1, 2):
                    if dx != 0 or dy != 0: n += int(old[(y + dy) % h * w + (x + dx) % w])
            new[y * w + x] = u8(1) if n == 3 or (n == 2 and old[y * w + x] == 1) else u8(0)
def run_life():
    a = [u8(1) if random_bit(i) else u8(0) for i in range(41 * 30)]
    b = [u8(0)] * len(a)
    for k in range(10):
        life(a, b, 41, 30)
        a, b = b, a
    return a
def random_bit(i: int) -> bool: return (i * 7919 + i * i * 31) % 5 < 2
test "game of life with bytes": same(run_life)

@gpu
def product(a: list[f32], b: list[f32], c: list[f32], n: int):
    parallel for i in range(n):
        for j in range(n):
            s = f32(0)
            for k in range(n): s += a[i * n + k] * b[k * n + j]
            c[i * n + j] = s
def run_product():
    n = 23
    c = [f32(0)] * (n * n)
    product(xs, ys, c, n)
    return c
test "product of matrices": near(run_product, 1e-4)

@gpu
def cube(a: gpu.Array3[i32]):
    d, h, w = a.shape
    parallel for z in range(d):
        for y in range(h):
            for x in range(w): a[z, y, x] += i32(z * 10000 + y * 100 + x)
def run_cube():
    a = gpu.zeros((9, 21, 33), i32)
    cube(a)
    cube(a)
    return a.ravel()
test "three dimensions": same(run_cube)

# ---------------------------------------------------------------- mistakes

def message(f) -> str:
    a, b = both(lambda: _message(f))
    assert a == b
    return a
def _message(f) -> str:
    try:
        f()
        gpu.sync()
    except Exception as e: return repr(e)
    return "nothing"
@gpu(races=True)
def wrong(a: list[int], k: int, how: int):
    parallel for i in range(4):
        if i == 2:
            if how == 0: a[i * k] = 1
            elif how == 1: a[i] = 10 // (k - 1)
            elif how == 2: raise ValueError("not like this")
            elif how == 3: a[i] = 9223372036854775807 - (0 - k)
            elif how == 4: assert k > 5
            elif how == 5: a[i] = int(u8(k + 255))
            elif how == 6: a[i] = a[-k * 10]
        else: a[i] = -1
test "errors come back with their text":
    assert message(lambda: wrong([0] * 10, 100, 0)) == "IndexError('list assignment index out of range')"
    assert message(lambda: wrong([0] * 10, 1, 1)) == "ZeroDivisionError('integer division or modulo by zero')"
    assert message(lambda: wrong([0] * 10, 1, 2)) == "ValueError('not like this')"
    assert message(lambda: wrong([0] * 10, 1, 3)) == "OverflowError('integer overflow')"
    assert message(lambda: wrong([0] * 10, 1, 5)) == "OverflowError('integer overflow')"
    assert message(lambda: wrong([0] * 10, 2, 6)) == "IndexError('list index out of range')"
    assert message(lambda: wrong([0] * 10, 1, 4)) == "AssertionError()"
test "the other iterations are done":
    a = [0] * 10
    try: wrong(a, 100, 0)
    except IndexError: pass
    assert a[0] == -1 and a[1] == -1 and a[4:] == [0] * 6

test "lists are given back when the function raises":
    a = [0] * 10
    try: and_then(a)
    except KeyError: pass
    assert a == [1] * 10
@gpu
def and_then(a: list[int]):
    parallel for i in range(len(a)): a[i] = 1
    raise KeyError("later")

@gpu
def between(a: list[int]) -> int:
    parallel for i in range(len(a)): a[i] = i
    s = a[3]
    a[3] = 100
    parallel for i in range(len(a)): a[i] = a[i] * 2
    return s + a[3] + sum(a)
test "ordinary code between the loops sees the lists": same(lambda: between([0] * 10))

test "arrays":
    a = gpu.array([1.5, 2.5, 3.0], f32)
    assert a.tolist() == [1.5, 2.5, 3.0] and a.sum() == 7 and a.min() == 1.5 and a.max() == 3 and len(a) == 3
    b = a.copy()
    b[0] += 10
    assert a[0] == 1.5 and b[0] == 11.5 and b[-1] == 3
    b.fill(2)
    assert b.tolist() == [2, 2, 2]
    c = gpu.array([[1, 2, 3], [4, 5, 6]])
    assert c.shape == (2, 3) and c[1, 0] == 4 and c.reshape(6)[5] == 6 and c.sum() == 21 and 5 in c
    assert gpu.arange(5).tolist() == [0, 1, 2, 3, 4] and gpu.ones(3).sum() == 3 and gpu.full((2, 2), 7)[1, 1] == 7
    s = gpu.array([V3(1, 2, 3), V3(4, 5, 6)])
    s[1].y = 50
    assert s[1] == V3(4, 50, 6) and [v.x for v in s] == [1, 4]
    try: c[2, 0] = 1
    except IndexError as e: assert "axis 0" in e.message
    a[0], a[1] = a[1], a[0]
    assert a.tolist() == [2.5, 1.5, 3]
    s[pick(1)].x += 7
    s[pick(0)].turn()
    assert s[1].x == 11 and s[0] == V3(-2, 1, 3)
def pick(i: int) -> int: return i

@gpu
def double(a: gpu.Array[i32], b: gpu.Array[i32]):
    parallel for i in range(len(a)): b[i] = a[i] * 2
test "ordinary code waits for the card before it touches an array":
    n = 1000000
    a, b = gpu.arange(n), gpu.zeros(n, i32)
    for k in range(20):
        double(a, b)
        assert b[n - 1] == a[n - 1] * 2
        double(a, b)
        a[n - 1] = i32(k)                  # must not be seen by the loop
        assert b[n - 1] == (2 * n - 2 if k == 0 else 2 * k - 2)
    double(a, b)
    total = 0
    parallel for x in b: total += int(x)
    assert total == sum([int(x) for x in b.tolist()])

test "operators and functions for whole arrays":
    def run_operators():
        a, b = gpu.array(xs), gpu.array(ys)
        c = (a * 2 + b - 0.5) / b
        c += a
        c *= 0.5
        d = gpu.map(lambda x: x * x + 1, gpu.array(small))
        e = 1 - a % 3
        return c.tolist() + [f32(x) for x in d.tolist()] + e.tolist() + gpu.sqrt(b).tolist() + (-a).tolist() + abs(a).tolist()
    near(run_operators, 1e-5)
    m = gpu.array([[1, 2], [3, 4]], f32)
    assert (m + m).tolist() == [[2, 4], [6, 8]] and (m * 3)[1, 1] == 12 and (2 / m)[0, 1] == 1
    m += m
    assert m.sum() == 20
    try: m + gpu.zeros((3, 2))
    except ValueError as e: assert "shapes" in e.message
test "products":
    def run_products():
        a = gpu.array(xs[:7 * 11]).reshape((7, 11))
        b = gpu.array(ys[:11 * 9]).reshape((11, 9))
        return (a @ b).ravel() + gpu.dot(a, gpu.array(ys[:11])).tolist() + [gpu.array(xs) @ gpu.array(ys)]
    near(run_products, 1e-3)
    try: gpu.zeros((2, 3)) @ gpu.zeros((2, 3))
    except ValueError as e: assert "matmul" in e.message
test "running sums":
    same(lambda: gpu.cumsum(gpu.array(ints)).tolist())
    assert gpu.cumsum(gpu.ones(1000, i32)).tolist() == [i32(i + 1) for i in range(1000)]
    assert len(gpu.cumsum(gpu.zeros(0))) == 0

@gpu
def noisy(out: gpu.Array2[f32], seed: int):
    h, w = out.shape
    parallel for y in range(h):
        for x in range(w):
            rng = gpu.Random(seed, y * w + x)
            out[y, x] = rng.random() if x % 4 == 0 else rng.uniform(-1, 1) if x % 4 == 1 else f32(rng.integers(10, 20)) if x % 4 == 2 else rng.normal()
test "random numbers for every iteration":
    def run_noisy():
        a = gpu.zeros((60, 100))
        noisy(a, 5)
        return a.ravel()
    near(run_noisy, 1e-4)
    a = run_noisy()
    r = [a[i] for i in range(0, len(a), 4)]
    assert 0 <= min(r) and max(r) < 1 and 0.45 < sum(r) / len(r) < 0.55
    assert {int(a[i]) for i in range(2, len(a), 4)} == set(range(10, 20))
    n = [float(a[i]) for i in range(3, len(a), 4)]
    assert abs(sum(n) / len(n)) < 0.1 and 0.9 < sum([x * x for x in n]) / len(n) < 1.1

@gpu
def shifted(a: gpu.Array[f32], b: gpu.Array2[f32]):
    parallel for i in range(len(a) - 1): a[i] = b[0, i + 1]
test "one array under two names is an error when a loop writes it":
    a = gpu.ones(10)
    shifted(a, gpu.zeros((1, 10)))
    assert a[0] == 0 and a[9] == 1
    assert "another name" in message(lambda: shifted(a, a.reshape((1, 10))))
    a.shape = (1000,)
    assert "the shape of an array" in message(lambda: shifted(a, gpu.zeros((1, 1000))))

class Scene:
    spots: gpu.Array[V3]
    size: f32
    def __init__(self, n: int):
        self.spots = gpu.full(n, V3(1, 2, 3))
        self.size = 2
    @gpu
    def grow(self, k: f32) -> f32:
        total = f32(0)
        parallel for i in range(len(self.spots)):
            self.spots[i] = self.spots[i].scaled(k * self.size)
            total += self.spots[i].x
        return total
test "methods, arrays that belong to objects":
    s = Scene(100)
    assert s.grow(0.5) == 100 and s.grow(1) == 200 and s.spots[99] == V3(2, 4, 6)

# ---------------------------------------------------------------- memory

test "memory that is used again is clean":
    for round in range(60):
        n = 1000 + round % 3 * 5000
        a = gpu.zeros(n, i32)
        assert a.sum() == 0 and a[n - 1] == 0
        filled = gpu.array([i32(round)] * n)
        assert filled[0] == round and filled[n - 1] == round and filled.sum() == n * round
        a.fill(i32(7))
        filled += 1
        assert a.sum() == 7 * n and filled.max() == round + 1
test "into a list that is there":
    a = gpu.array(xs)
    a *= 2
    out = [f32(0)] * N
    a.read_into(out)
    assert out == [x * 2 for x in xs]
    try:
        a.read_into([f32(0)] * 3)
        assert False
    except ValueError: pass
test "short loops at home take the processor, those at the card the card":
    gpu._all(False)
    before = gpu._done()
    a = gpu.zeros(10)
    a.fill(f32(2))
    assert a.sum() == 20.0 and gpu._done() == before
    gpu._all(True)

# ---------------------------------------------------------------- the edges of the numbers

@gpu
def quotients(a: list[int], b: list[int], out: list[int]):
    parallel for i in range(len(a)): out[i] = a[i] // b[i]
@gpu
def quotients32(a: list[i32], b: list[i32], out: list[i32]):
    parallel for i in range(len(a)): out[i] = a[i] // b[i]
@gpu
def quotients16(a: list[i16], b: list[i16], out: list[i16]):
    parallel for i in range(len(a)): out[i] = a[i] // b[i]
@gpu
def steps32(a: list[i32], b: list[i32], out: list[i32], op: i32):
    parallel for i in range(len(a)): out[i] = a[i] + b[i] if op == 0 else a[i] - b[i] if op == 1 else a[i] * b[i]
@gpu
def steps_u32(a: list[u32], b: list[u32], out: list[u32], op: i32):
    parallel for i in range(len(a)): out[i] = a[i] + b[i] if op == 0 else a[i] - b[i] if op == 1 else a[i] * b[i]
@gpu
def steps16(a: list[i16], b: list[i16], out: list[i16], op: i32):
    parallel for i in range(len(a)): out[i] = a[i] + b[i] if op == 0 else a[i] - b[i] if op == 1 else a[i] * b[i]
def result(f) -> str:
    try: return str(f())
    except (OverflowError, ZeroDivisionError) as e: return type(e).__name__
test "every pair of numbers at the edges gives the same, or the same error":
    def pair32(x: i32, y: i32, op: int) -> i32:
        out = [i32(0)]
        if op == 3: quotients32([x], [y], out)
        else: steps32([x], [y], out, i32(op))
        return out[0]
    def pair16(x: i16, y: i16, op: int) -> i16:
        out = [i16(0)]
        if op == 3: quotients16([x], [y], out)
        else: steps16([x], [y], out, i32(op))
        return out[0]
    def pair_u32(x: u32, y: u32, op: int) -> u32:
        out = [u32(0)]
        steps_u32([x], [y], out, i32(op))
        return out[0]
    def pair(x: int, y: int) -> int:
        out = [0]
        quotients([x], [y], out)
        return out[0]
    def on(card: bool) -> list[str]:
        old = gpu.use(card)
        r: list[str] = []
        for op in range(4):
            for x in (-2147483648, -2147483647, -46341, -1, 0, 1, 46341, 2147483647):
                for y in (-2147483648, -46341, -1, 0, 1, 2, 46341, 2147483647): r.append(result(lambda: pair32(i32(x), i32(y), op)))
            for x in (-32768, -182, -1, 0, 182, 32767):
                for y in (-32768, -1, 0, 1, 182, 32767): r.append(result(lambda: pair16(i16(x), i16(y), op)))
        for op in range(3):
            for x in (0, 1, 65535, 65536, 2147483648, 4294967295):
                for y in (0, 1, 65536, 65537, 4294967295): r.append(result(lambda: pair_u32(u32(x), u32(y), op)))
        for x in (-9223372036854775807 - 1, -9223372036854775807, -4294967296, -1, 0, 9223372036854775807):
            for y in (-9223372036854775807 - 1, -4294967296, -1, 0, 1, 9223372036854775807): r.append(result(lambda: pair(x, y)))
        gpu.use(old)
        return r
    a, b = on(True), on(False)
    assert a == b, [(i, a[i], b[i]) for i in range(len(a)) if a[i] != b[i]][:6]

@gpu
def hidden(a: list[i32], out: list[i32], c: i32):
    parallel for i in range(len(a)): out[i] = i32(0) % ((a[i] * c) & 127 | 1)
@gpu
def huge(a: list[f32], out: list[f32]):
    parallel for i in range(len(a)): out[i] = f32(math.floor(a[i] * 0.5))
test "a mistake counts also where the result is known without it":
    def small() -> list[i32]:
        out = [i32(0)] * 2
        hidden([i32(5), 7], out, 3)
        return out
    def large() -> list[i32]:
        out = [i32(0)] * 2
        hidden([i32(5), 2147483647], out, 3)
        return out
    same(small)
    a, b = both(lambda: result(large))
    assert a == b == "OverflowError"
test "floats that are rounded may be larger than 32 bits, but not than int":
    def wide() -> list[f32]:
        out = [f32(0)] * 3
        huge([f32(1e15), -3.5, 7], out)
        return out
    def beyond() -> list[f32]:
        out = [f32(0)] * 1
        huge([f32(1e20)], out)
        return out
    same(wide)
    a, b = both(lambda: result(beyond))
    assert a == b == "OverflowError"
