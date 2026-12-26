# Every corner of the expressions of arrays: the same text runs in Cypra (one loop, CYPRA_FUSE=off) and in CPython with NumPy
import numpy as np
import zlib
np.seterr(all="ignore")
# the numbers as bits: -0.0 and the sign of inf count, all nan are alike
def bits(name: str, a):
    b = np.asarray(a)
    v = [repr(float(x)) for x in b.ravel()]
    print(name, b.shape, b.dtype, " ".join(v if len(v) < 300 else v[:20]), len(v), zlib.crc32(" ".join(v).encode()))
special = [0.0, -0.0, 1.0, -1.0, 2.5, -2.5, 1e308, -1e308, 5e-324, -5e-324, 1e-308, float("inf"), -float("inf"), float("nan"), 3.0, 1.0 / 3.0]
x = np.array([a for a in special for _ in special])
y = np.array([b for _ in special for b in special])
def all_pairs(x, y, tag: str):
    bits(tag + " quotient", x / y)
    bits(tag + " quotients", x / y + 0.0)
    bits(tag + " number behind", (x + 0.0) / 0.0)
    bits(tag + " number behind -0", (x * 1.0) / -0.0)
    bits(tag + " number in front", 1.0 / (y * 1.0))
    bits(tag + " zero in front", 0.0 / (y * 1.0))
    bits(tag + " products", x * y - x / y)
    bits(tag + " remainder", (x + 0.0) % y)
    bits(tag + " floor", (x + 0.0) // y)
    bits(tag + " remainder of a number", (x + 0.0) % 2.5 + (x * 1.0) % -2.5)
    bits(tag + " maximum", np.maximum(x, y) * 1.0)
    bits(tag + " minimum", np.minimum(x * 1.0, y))
    bits(tag + " maximum with nan", np.maximum(x * 1.0, float("nan")))
    bits(tag + " minimum with a number", np.minimum(0.0, x * 1.0) + 0.0)
    bits(tag + " negative", -(x * 1.0))
    bits(tag + " root", np.sqrt(np.abs(x) * 1.0) - np.sqrt(y * 1.0))
    bits(tag + " rounded", np.floor(x * 0.5) + np.ceil(y * 0.5) - np.rint(x * 1.5) * np.trunc(y))
    bits(tag + " squares", (x * 1.0) ** 2 - np.square(y))
    bits(tag + " signs", np.sign(x * 1.0) * y)
all_pairs(x, y, "float64")
all_pairs(x.astype(np.float32), y.astype(np.float32), "float32")
f = np.array([1e38, 3e38, -3e38, 1e-45, 16777217.0, 0.1], dtype=np.float32)
bits("float32 overflow", f * 10 - f)
bits("float32 rounding", f * 0.1 + f / 3 - 0.7)
bits("float32 with a large number", f * 1e300 + 1.0)
bits("float32 and float64", f * 0.1 + np.arange(6) / 7.0)

# whole numbers with every sign and zero, and at their ends
ints = [0, 1, -1, 2, -2, 7, -7, 9223372036854775807, -9223372036854775807 - 1, 4611686018427387904, 10]
i = np.array([a for a in ints for _ in ints])
j = np.array([b for _ in ints for b in ints])
bits("int remainder", (i + 0) % j)
bits("int floor", (i + 0) // j)
bits("int remainder of a number", (i + 0) % 7 + (i + 0) % -7 + (i * 1) % 1)
bits("int floor of a number", (i + 0) // 7 - (i + 0) // -7 + (i + 0) // -1)
bits("int by zero", (i + 1) % 0 + (i + 1) // 0)
bits("int wraps", i * j + i - j * 3)
bits("int quotient", (i + 0) / j)
bits("int quotient of a number", (i * 1) / 0 + 1.0)
bits("int negative", -(i + 0) - 1)
bits("int absolute", np.abs(i * 1) + 0)
bits("int maximum", np.maximum(i, j) - np.minimum(i * 1, 3))
bits("int and float", i * 0.5 + j)
bits("int and bool", i * True + 1)
bits("int root", np.sqrt(np.abs(i * 1) + 1.0))
b8 = np.array([200, 100, 255, 0, 1], dtype=np.uint8)
bits("small ints wrap", b8 * 2 + b8)
bits("small ints and floats", b8 * 0.5 + 1.0)
i8 = np.array([127, -128, -1, 5], dtype=np.int8)
bits("signed small ints", i8 + i8 * 2 - 1)
i32 = np.array([2147483647, -2147483648, 3], dtype=np.int32)
bits("int32", i32 * 2 + i32)
bits("int32 and int64", i32 * 2 + np.array([1, 2, 3]))
flags = np.array([True, False, True])
bits("bools", flags * 2.0 + flags)
bits("bools and ints", (flags + 1) * np.array([1, 2, 3]))
for small in range(3):
    try:
        if small == 0: print((b8 * 2 + 300).tolist())
        elif small == 1: print((b8 * 1 - 1).tolist())
        else: print((i8 * 2 + 128).tolist())
    except OverflowError as e: print("OverflowError", e)

# sizes: nothing, one element, no dimensions
for n in (0, 1, 2, 7, 8, 9, 15, 16, 17, 127, 128, 129, 1023, 1024, 1025, 1031, 5119, 5121):
    u = np.arange(n) / 3.0 - 1.0
    v = np.arange(n) % 7 - 2.5
    bits("line", (u * v + 1.0) / (v - 0.5))
    print(n, repr(float((u * v + 1.0).sum())), repr(float(np.sum(u - v * 0.1))), repr(float((u * 0.7).mean())) if n > 0 else "")
    w = u * 1.0
    w += v * 2.0 - 1.0
    w[1:] += w[:-1] * 0.5
    w[:-1] -= w[1:] * 0.25 + 1.0
    w[:] = w[::-1] + 1.0
    w[::-1] = w * 0.5 + 1.0
    bits("overlaps", w)
none = np.zeros((0, 3))
bits("no rows", none * 2.0 + 1.0)
bits("no rows and a row", (none + np.arange(3)) * 0.5)
bits("sums of no rows", (none * 2.0 + 1.0).sum(axis=1))
bits("sums over no rows", (none * 2.0 + 1.0).sum(axis=0))
bits("sums of empty rows", (np.zeros((4, 0)) * 2.0 + 1.0).sum(axis=1))
print(repr(float((none * 2.0 + 1.0).sum())))
point = np.array(3.0)
print(float(point * 2.0 + 1.0), float(-point), (np.arange(3) * point + 1.0).tolist(), float((point * 2.0 + 1.0).sum()))
single = np.array([[5.0]])
bits("one element", single * 2.0 - 1.0 + np.arange(3))
bits("one element, sum", (single * np.arange(4) + 1.0).sum(axis=1))

# parts of an array that is written, in both directions and shifted by every distance
def fresh() -> np.ndarray[float, (int, int)]: return np.arange(12 * 90).reshape(12, 90) * 1.5 - 200.0
for d in range(1, 5):
    a = fresh()
    a[d:] = a[:-d] * 0.5 + 1.0
    bits("down", a.sum(axis=1))
    a = fresh()
    a[:-d] = a[d:] * 0.5 + 1.0
    bits("up", a.sum(axis=1))
    a = fresh()
    a[:, d:] = a[:, :-d] * 0.5 + 1.0
    bits("right", a[3])
    a = fresh()
    a[:, :-d] = a[:, d:] * 0.5 + 1.0
    bits("left", a[3])
    a = fresh()
    a[d:] += a[:-d] * 0.5 + 1.0
    a[:, d:] -= a[:, :-d] * 0.25 - 1.0
    a[:, :-d] *= a[:, d:] * 0.01 + 1.0
    bits("in place", a.sum(axis=1))
    a = fresh()
    a[::-1] = a * 0.5 + 1.0
    a[:, ::-1] = a - 2.0 * a
    bits("backwards", a.sum(axis=1))
    a = fresh()
    s = a[:12, :12]
    s[:] = s.T * 2.0 + 1.0
    s += s.T * 0.5 - 1.0
    bits("its own transposed", a[:, 5])
    a = fresh()
    a[1:-1, 1:-1] = (a[:-2, 1:-1] + a[2:, 1:-1] + a[1:-1, :-2] + a[1:-1, 2:]) * 0.25
    a[1:-1, 1:-1] = a[1:-1, 1:-1] * 0.5 + a[1:-1, 1:-1] / 3.0
    a[1:-1, 1:-1] += (a[:-2, 1:-1] - a[2:, 1:-1]) * 0.125
    bits("stencil", a.sum(axis=1))
    a = fresh()
    a[:, ::2] = a[:, 1::2] * 2.0 - 1.0
    a[::3] += a[2::3] * 0.5 + 1.0
    a[2:4] = np.arange(90) * 0.5 + 1.0
    a[4:6] = np.arange(2).reshape(2, 1) * 0.5 + 1.0
    bits("steps", a.sum(axis=1))
k = np.arange(40) * 7 % 11
k[1:] += k[:-1] * 2 + 1
k[:-3] = k[3:] * k[3:] - 1
k[::-1] -= k * 3 + 1
k //= 3
k %= 5
bits("ints in place", k)
zeros = np.array([0.0, -0.0, 1.0, float("nan"), -0.0, 0.0, 2.0])
bits("clip", np.clip(zeros, 0.0, 1.0))
bits("clip 2", np.clip(zeros * 1.0, -0.0, 1.5))
bits("clip 3", np.clip(-zeros, np.array([0.0] * 7), np.array([1.0] * 7)))
bits("clip low", np.clip(zeros, 0.0, None))
bits("clip high", np.clip(zeros, None, 0.0))
bits("clip ints", np.clip(np.arange(9) - 4, -2, 3))
bits("clip small ints", np.clip(np.arange(9, dtype=np.uint8), 2, 5))
bits("largest of a column", np.array([[0.0, -0.0], [-0.0, 0.0]]).max(axis=0))
