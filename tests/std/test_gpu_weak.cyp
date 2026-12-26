# In a loop on the card a variable that starts as a plain number, such as 0.0, has the type of what it is calculated with (compiler/src/check/widen.rs)
import gpu
import math

gpu._all(True)

@gpu
def sparse(start, column, value, x, y):
    parallel for i in range(len(y)):
        s = 0.0
        for k in range(start[i], start[i + 1]): s += value[k] * x[column[k]]
        y[i] = s
test "a sum that starts with 0.0":
    y = gpu.zeros(3)
    sparse(gpu.array([0, 2, 2, 3], u32), gpu.array([0, 1, 2], u32), gpu.array([1.5, 2, 3], f32), gpu.array([4.0, 5, 6], f32), y)
    assert y.tolist() == [f32(16), f32(0), f32(18)]
    for on in [True, False]:
        gpu.use(on)
        z = gpu.zeros(1)
        # 2**24 and then ones: an f32 does not change any more, a float would
        sparse(gpu.array([0, 3], u32), gpu.array([0, 1, 1], u32), gpu.array([16777216, 1, 1], f32), gpu.array([1, 1], f32), z)
        assert z[0] == 16777216
    gpu.use(True)

@gpu
def picture(out: gpu.Array2[i32], limit: int):
    h, w = out.shape
    parallel for y in range(h):
        for x in range(w):
            cx, cy = f32(x) / f32(w) * 3.5 - 2.5, f32(y) / f32(h) * 2.0 - 1.0
            a = b = 0.0
            n = 0
            while n < limit and a * a + b * b <= 4.0:
                a, b = a * a - b * b + cx, 2.0 * a * b + cy
                n += 1
            out[y, x] = i32(n)
@gpu
def picture32(out: gpu.Array2[i32], limit: int):
    h, w = out.shape
    parallel for y in range(h):
        for x in range(w):
            cx, cy = f32(x) / f32(w) * 3.5 - 2.5, f32(y) / f32(h) * 2.0 - 1.0
            a = b = f32(0)
            n = 0
            while n < limit and a * a + b * b <= 4.0:
                a, b = a * a - b * b + cx, 2.0 * a * b + cy
                n += 1
            out[y, x] = i32(n)
test "two variables with one start":
    p, q = gpu.zeros((60, 80), i32), gpu.zeros((60, 80), i32)
    picture(p, 100)
    picture32(q, 100)
    assert p.tolist() == q.tolist()

@gpu
def kinds(xs: gpu.Array[f32], ys: gpu.Array[f32], zs: gpu.Array[f64]):
    parallel for i in range(len(xs)):
        low, high = 1e9, -1e9
        total, plain = 0.0, 0.5
        for k in range(3):
            v = xs[i] * f32(k)
            low, high = min(low, v), max(high, v)
            total += v
            plain = plain * 2.0 + 1.0
        ys[i] = high - low + total + plain
        wide = 0.0
        wide += zs[i]                                       # this one meets numbers with 64 bits
        zs[i] = wide * 0.1
test "several variables, and one with 64 bits":
    xs, ys, zs = gpu.array([f32(1.5), f32(-2)]), gpu.zeros(2), gpu.array([1.0, 3.0], f64)
    kinds(xs, ys, zs)
    assert ys.tolist() == [f32(3 + 4.5 + 11), f32(4 - 6 + 11)]
    assert zs.tolist() == [1.0 * 0.1, 3.0 * 0.1]

@gpu
def everything(xs: gpu.Array[f32]):
    s = 0.0                                                 # over all iterations: this stays exact
    parallel for i in range(len(xs)): s += xs[i]
    return s
test "a sum over all iterations stays exact":
    n = 100000
    r = everything(gpu.full(n, f32(0.1)))
    assert isinstance(r, float)
    assert abs(r - n * float(f32(0.1))) < 1e-6

@gpu(f64=True)
def exact(xs: gpu.Array[f32], ys: gpu.Array[f64]):
    parallel for i in range(len(ys)):
        s = 0.0
        for k in range(len(xs)): s += xs[k]
        ys[i] = s
test "f64=True keeps 64 bits":
    ys = gpu.zeros(2, f64)
    exact(gpu.array([16777216, 1, 1], f32), ys)
    assert ys.tolist() == [16777218.0, 16777218.0]

# ---- every variable by itself; what is written down counts; 32 and 64 bits in one calculation; the same on card and processor; no number loses bits unseen
@gpu
def apart(xs: gpu.Array[f32], zs: gpu.Array[f64], ys: gpu.Array[f32], ws: gpu.Array[f64]):
    parallel for i in range(len(xs)):
        a = b = c = 0.0
        a += xs[i]                                          # f32
        b += zs[i]                                          # float
        c = c + 0.1                                         # meets nothing: float
        ys[i] = a
        ws[i] = b + c
test "each variable has its own type":
    third = 1.0 / 3.0
    for on in [True, False]:
        gpu.use(on)
        ys, ws = gpu.zeros(1), gpu.zeros(1, f64)
        apart(gpu.array([f32(third)]), gpu.array([third], f64), ys, ws)
        assert ys[0] == f32(third) and ws[0] == third + 0.1, f"{ws[0]}"
    gpu.use(True)

@gpu
def written(xs: gpu.Array[f32], ws: gpu.Array[f64]):
    parallel for i in range(len(xs)):
        a: float = 0.0
        b = f64(0)
        c = float(0)
        a += xs[i]
        b += xs[i]
        c += xs[i]
        big = 16777216.0                                    # f32 cannot tell 2**24 + 1 from 2**24
        ws[i] = (a + big + 1.0) + (b + 16777216.0 + 1.0) + (c + 16777216.0 + 1.0) - 3.0 * 16777216.0
test "a type that is written down stays":
    for on in [True, False]:
        gpu.use(on)
        ws = gpu.zeros(1, f64)
        written(gpu.array([f32(0)]), ws)
        assert ws[0] == 3.0, f"{ws[0]}"
    gpu.use(True)

@gpu
def mixed(xs: gpu.Array[f32], zs: gpu.Array[f64], ws: gpu.Array[f64], ys: gpu.Array[f32]):
    parallel for i in range(len(xs)):
        s = 0.0
        s += xs[i]
        s += zs[i]                                          # an f32 and a float are a float: the sum has 64 bits
        ws[i] = s + xs[i] * zs[i]
        t = 0.0
        t += xs[i] * 0.1                                    # a constant takes the other type, as everywhere in the language
        ys[i] = t
test "32 and 64 bits in one calculation":
    x, z = f32(1.0 / 3.0), 1.0 / 7.0
    for on in [True, False]:
        gpu.use(on)
        ws, ys = gpu.zeros(1, f64), gpu.zeros(1)
        mixed(gpu.array([x]), gpu.array([z], f64), ws, ys)
        assert ws[0] == float(x) + z + float(x) * z, f"{ws[0]}"
        assert ys[0] == x * f32(0.1)
    gpu.use(True)

# a mistake in a calculation that nobody needs is a mistake all the same
@gpu
def unused(b: gpu.Array[i32], out: gpu.Array[i32]):
    parallel for i in range(len(b)):
        lost = abs(b[i])
        out[i] = 1
@gpu
def unused_minus(b: gpu.Array[i32], out: gpu.Array[i32]):
    parallel for i in range(len(b)):
        lost = -b[i]
        out[i] = 1
@gpu
def unused_small(b: gpu.Array[i32], out: gpu.Array[i32]):
    parallel for i in range(len(b)):
        lost = u8(b[i])
        out[i] = 1
def fails(f, v: i32) -> bool:
    try:
        f(gpu.array([i32(5), v]), gpu.zeros(2, i32))
        gpu.sync()
    except OverflowError: return True
    except ValueError: return True
    return False
test "an overflow counts even when nobody needs the number":
    for on in [True, False]:
        gpu.use(on)
        assert fails(unused, i32(-2147483648)) and not fails(unused, i32(-7))
        assert fails(unused_minus, i32(-2147483648)) and not fails(unused_minus, i32(-7))
        assert fails(unused_small, i32(300)) and not fails(unused_small, i32(7))
    gpu.use(True)
