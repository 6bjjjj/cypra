# Expressions of whole arrays, which the compiler makes one loop of: the same results as NumPy to the last bit, the same errors
import numpy as np
import zlib
np.seterr(all="ignore")

def show(name: str, a): print(name, a.shape, a.dtype, [float(v) for v in a.ravel()[:4]], float(a.sum()), a.strides)
def bits(a) -> str:
    n = 0
    for v in a.ravel():
        n = (n * 31 + hash_of(float(v))) % 1000000007
    return str(n)
def hash_of(x: float) -> int: return int(x * 1048576) % 1000003 if x == x and abs(x) < 1e12 else 7 if x != x else 11 if x > 0 else 13

n = 5000
x = np.arange(n) / 7.0
y = np.arange(n) % 97 / 97.0 + 0.25
z = 1.0 - x
k = 3
r = 3.0 * x * x + 2.0 * y * z - (x + y) * 0.5 + (z - 0.25) * (z - 0.25) + k
show("polynomial", r)
print(bits(r))
show("quotients", (x - y) / (y + 2.0) - 1.0 / (x + 1.0) + -x / 3)
show("negative", -(x * y) - -z)
w = x[:20] - 1.0
print(((w - w) / (w - w) + 1.0)[:3], (1.0 / (w * 0.0) - 1.0)[:9], (-1.0 / (w - w) * 2.0)[:2])

a = np.arange(60 * 70).reshape(60, 70) / 9.0
row = np.arange(70) / 70
column = (np.arange(60) / 60).reshape(60, 1)
show("rows", (a - row) * column + k)
show("rows 2", a / (1.0 + row) - column)
show("table", column * row + row - column)
p = np.arange(90).reshape(30, 1, 3) / 7.0
q = np.arange(150).reshape(1, 50, 3) / 11.0
show("triples", p - q * (1.0 + k))
show("four", (np.arange(24).reshape(2, 1, 4, 3) / 5.0 + np.arange(6).reshape(3, 2)[:, :1].reshape(3, 1, 1) * 0.5) * 2.0 - 1.0)

# views: steps, turned around, transposed
s = x[::2] * 2.0 + y[1::2] - z[2500:]
show("steps", s)
show("backwards", x[::-1] * y + z[::-1])
b = a[1:-1, 1:-1] * 4.0 - a[:-2, 1:-1] - a[2:, 1:-1] - a[1:-1, :-2] - a[1:-1, 2:]
show("neighbours", b)
show("transposed", a.T * 2.0 + 1.0)
print(float(((a.T - row.reshape(70, 1)) * 0.5 + a.T).sum()))
one = np.arange(3).reshape(1, 3) / 2.0
show("one row", one * 2.0 + np.arange(3) / 4.0 - 1.0)
nothing = np.zeros((0, 4))
print((nothing * 2.0 + 1.0).shape, (np.zeros(0) + 1.0 - np.zeros(0)).shape)

# single precision, and whole numbers next to it
f = np.arange(40, dtype=np.float32) / np.float32(3)
g = f * 2.5 + f / 7 - 1
print(g.dtype, [float(v) for v in g[:5]])
i = np.arange(8)
print(i * 2 + 1 - i, i * 0.5 + 1.0, (i * i + i).dtype)

# the order in which things happen
def told(name: str, v):
    print("->", name)
    return v
print((told("a", x[:3]) * told("b", 2.0) + told("c", y[:3]))[:1] * 0.0)
def change(v):
    v[0] = 100.0
    return 1.0
c = np.ones(3)
print(c * 2.0 + change(c), c)
for wrong in range(3):
    try:
        if wrong == 0: print(x[:3] * 2.0 + y[:4])
        elif wrong == 1: print((a - row[:5]) * column[:7])
        else: print(x[:3] * 2.0 + 1.0 / (k - 3))
    except ValueError as e: print(e)
    except ZeroDivisionError: print("a division by zero")

# into the same variable, in a loop, in functions
v = np.zeros(1000)
for t in range(5): v = v * 0.5 + x[:1000] - v / (t + 1.0)
show("again", v)
def smooth(u, h: float): return (u[2:] - 2.0 * u[1:-1] + u[:-2]) / (h * h)
show("smooth", smooth(y, 0.5))
class Net:
    def __init__(self): self.w = np.arange(12).reshape(3, 4) / 12.0
    def step(self, g, rate: float): self.w = self.w - rate * g + 0.01 * self.w
net = Net()
for t in range(3): net.step(np.ones((3, 4)) * t, 0.1)
show("net", net.w)

# functions of whole arrays among them
show("root", np.sqrt(x * x + y * y + z * z) / (1.0 + np.abs(x - y) * k))
show("powers", (x - 3.0) ** 2 - y ** 2 + np.square(z) * 0.5)
show("rounded", np.floor(x * 2.5) - np.ceil(y) + np.rint(z / 3.0) * np.sign(x - 1.0) - np.trunc(-x))
print(np.sqrt(f + 1.0).dtype, [float(v) for v in (np.sqrt(f + 1.0) * 3 - f)[:4]])

# sums of expressions, which need no array
print(float(((x - y) * (x - y)).sum()), float(np.sum(x * 0.1 + z)), float((x[:7] * y[:7]).sum()), float((x[:0] * 2.0).sum()))
print(float(((a - row) * column).sum()), float((a.T * 2.0 + 1.0).sum()), float((a[::2, 1:9] * 3.0).sum()), float((f * f + 1.0).sum()))
m = np.arange(200000) / 13.0
print(float((m * m - 0.5 * m).sum()), float(np.sqrt(m + 1.0).sum()), float((-m).sum()))
try: print((x[:3] * y[:4]).sum())
except ValueError as e: print(e)

# into an array that is there
def changed(name: str, a): print(name, zlib.crc32(a.tobytes()), a.shape)
c = x * 1.0
c += y * 2.0 - 1.0
c -= x / (y + 1.0)
c *= c * 0.001 + 0.5
c /= y + z * 0.1
changed("in place", c)
c[1:] += c[:-1] * 0.5 + 1.0
changed("shifted", c)
c[::2] -= c[1::2] * y[::2]
changed("steps", c)
b = a * 1.0
b += row * column - 1.0
b -= b.T[:60, :60].sum() * 1e-9 + b * 0.5
changed("table", b)
s = b[:60, :60]
s += s.T * 2.0 + 1.0
changed("its own transposed", b)
keep = c
c += c * 0.5 + c
print(keep is c, bool((keep == c).all()))
net.w -= 0.5 * net.w + 1.0
changed("field", net.w)
try: c += y[:7] * 2.0
except ValueError as e: print(e)
f += f * 0.5
print(f.dtype, zlib.crc32(f.tobytes()))
print(float(((x - y) ** 2).mean()), float(np.mean(a * row)), float((f * 2.0 - 1.0).mean()), float((m * 0.5).mean()), float((a.T * 0.5).mean()))

# arrays that only the next statement reads
def through(u, v, k: float) -> float:
    r = u * u + v * k
    s = r - u
    return float(s.sum())
print(through(x, y, 0.5), through(a, row, 2.0), through(a, column, 2.0))
def twice(u, v):
    r = u * v + 1.0
    s = r * 2.0
    return repr(float((r + s).sum()))
def loop(u, v) -> str:
    total = 0.0
    for k in range(4):
        b = (u - v) * 0.5 + k
        c = b / (1.0 + v) - u
        total += float(c.sum())
        d = c * 2.0
        c = d - v
        total -= float(c.mean())
    return repr(total)
print(twice(x, y), loop(x, y), loop(a, row), loop(a, column))
def fails(u, v, w):
    r = u + v * 2.0
    return r * w
for t in ((x[:3], y[:4], z[:5]), (x[:3], y[:3], z[:5])):
    try: print(fails(t[0], t[1], t[2]))
    except ValueError as e: print(e)
def changes_first(u):
    r = u * 2.0 + 1.0
    u += 1.0
    return repr(float(r.sum()))
print(changes_first(np.arange(5) / 2.0))

# into a part of an array
u = a * 1.0
w2 = np.zeros((60, 70))
for t in range(3):
    w2[1:-1, 1:-1] = 0.25 * (u[:-2, 1:-1] + u[2:, 1:-1] + u[1:-1, :-2] + u[1:-1, 2:]) - 0.1
    u[1:-1, 1:-1] = w2[1:-1, 1:-1] * 0.9 + u[1:-1, 1:-1] * 0.1
changed("stencil", u)
u[1:-1, 1:-1] = (u[:-2, 1:-1] + u[2:, 1:-1]) * 0.5
changed("overlapping", u)
u[:, ::2] = u[:, 1::2] * 2.0 - 1.0
u[2:4] = row * 3.0 + 1.0
u[::-1] = a * 0.5 + 1.0
changed("steps and rows", u)
c[:] = x * y + 2.0
c[10:20] = c[30:40] * 0.5 + c[10:20]
changed("line", c)
try: u[1:-1, 1:-1] = a * 2.0 + 1.0
except ValueError as e: print(e)
g2 = np.zeros((5, 6, 7))
g2[1:4, 1:5, 1:6] = np.arange(60).reshape(3, 4, 5) * 0.5 - 1.0
g2[1:4, 1:5, 1:6] -= g2[:3, :4, :5] * 0.25 + 1.0
changed("three dimensions", g2)

# sums of rows
show("rows of a table", (a * row - column).sum(axis=1))
show("rows of three", ((p - q) * (p - q)).sum(axis=2))
show("lengths", np.sqrt(((p - q * 2.0) ** 2).sum(axis=-1)) * 0.5)
show("means", (a * 2.0 + 1.0).mean(axis=1))
big = np.arange(400000).reshape(200, 2000) / 7.0
show("long rows", (big * big - big).sum(axis=1))
show("columns", (a * 2.0 + 1.0).sum(axis=0))
print((nothing * 2.0).sum(axis=1).shape, (np.zeros((3, 0)) + 1.0).sum(axis=1))

# used several times by the next statement
def spread_of(u, v) -> float:
    d = u - v * 0.5
    return float((d * d + d).sum())
def distances(u, v):
    d = u - v
    e = np.sqrt((d * d).sum(axis=2))
    return e
def keeps(u, v):
    d = u - v
    d2 = d * d
    return d2 + d
def handed_on(u):
    d = u * 2.0 + 1.0
    return told("d", d) * d
print(spread_of(x, y), spread_of(a, row), distances(p, q)[3, :3], keeps(x, y)[:3], handed_on(x[:3]))

# whole numbers, and types next to each other
i = np.arange(3000) * 7919 % 1009 - 400
j = np.arange(3000) % 13 - 5
def ints(name: str, a): print(name, a.shape, a.dtype, zlib.crc32(a.tobytes()))
ints("ints", i * i - 3 * j + i * j * 1000003)
ints("ints with floats", i * 0.5 + j / 3 - x[:3000])
ints("divided", (i + 1) / (j + 0) + 1.0)
ints("remainders", (i * 3 + 1) % 7 - i // 5 + (-j) % (i * i + 1))
ints("float remainders", (x - 300.0) % 7.5 + x // 0.3 - (x * 2.0) % (y - 0.5))
ints("absolute", np.abs(i * j) + np.abs(-i) - 1)
ints("into ints", i * 1)
i += j * j + 1
i -= i * 2
ints("in place", i)
ints("roots of ints", np.sqrt(i * i + j * j) * 2)
ints("largest", np.maximum(x * 0.5 - 3.0, np.minimum(y * 100.0, 40.0)) + 1.0)
ints("largest int", np.maximum(i * 2, j) - np.minimum(i, 3))
ints("clipped", np.maximum(0.0, z + 5.0) * np.add(x, y) - np.multiply(x, 2.0))
ints("single and double", f * 2.0 + x[:40] * 0.1 - f)
ints("single and int", f * i[:40] + f)
ints("bool", x * True + 1.0)
large = np.arange(5) + 9223372036854775800
ints("wraps", large * 2 + large)
print((np.array([0.0, -0.0, np.nan, 1.0]) * 1.0 + 0.0).tolist(), (np.maximum(np.array([np.nan, 1.0, 2.0]) * 1.0, 1.5) + 0.0).tolist())

# in place with elements of another type, which can never be the same list
w = np.arange(12).reshape(3, 4) * 1.0
v = np.arange(12).reshape(3, 4)
w /= (v + 1.0) * 2.0 + v
w += v * 0.5 + w
w[1:] = v[:-1] * 0.5 + w[1:]
print(w.tolist())
