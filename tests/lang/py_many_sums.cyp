# The same sum of products for many lists: the compiler calculates several sums at once (cgen/dots.rs), and no bit of any of them may change.
import math

def dot(a: list[float], b: list[float]) -> float:
    s = 0.0
    for x, y in zip(a, b): s += x * y
    return s

def dot_from(a: list[float], b: list[float]) -> float:
    s = -0.0
    for x, y in zip(b, a): s = s + y * x
    return s

def dot_first(a: list[float], b: list[float]) -> float:
    s = 0.5
    for k in range(len(a)): s += b[k] * a[k]
    return s

def dot_second(a: list[float], b: list[float]) -> float:
    s = 0.0
    for i in range(len(b)): s += a[i] * b[i]
    return s

def product(a: list[list[float]], columns: list[list[float]]) -> list[list[float]]: return [[dot(row, column) for column in columns] for row in a]
def turned(a: list[list[float]], columns: list[list[float]]) -> list[list[float]]: return [[dot_from(column, row) for column in columns] for row in a]
def some(a: list[list[float]], columns: list[list[float]], lo: int, hi: int) -> list[list[float]]: return [[dot_first(a[i], column) for column in columns] for i in range(lo, hi)]
def some_second(a: list[list[float]], columns: list[list[float]], lo: int, hi: int) -> list[list[float]]:
    out: list[list[float]] = []
    for i in range(lo, hi): out.append([dot_second(a[i], c) for c in columns])
    return out
def times(a: list[list[float]], v: list[float]) -> list[float]: return [dot(row, v) for row in a]

seed = 12345
def rnd() -> float:
    global seed
    seed = (seed * 1103515245 + 12345) % 2147483648
    return (seed / 2147483648 - 0.5) * 10.0 ** (seed % 7 - 3)

def matrix(rows: int, columns: int) -> list[list[float]]: return [[rnd() for _ in range(columns)] for _ in range(rows)]

def text(m: list[list[float]]) -> str:
    h = 0
    for row in m:
        for x in row:
            for c in repr(x): h = (h * 31 + ord(c)) % 1000000007
    return f"{len(m)} {len(m[0]) if m else 0} {h}"

# all kinds of rests
for rows, columns, n in [(1, 8, 16), (5, 7, 16), (3, 9, 15), (6, 8, 16), (7, 25, 17), (13, 31, 40), (2, 48, 255), (97, 8, 16), (9, 10, 256), (8, 11, 257), (100, 24, 33), (4, 23, 600)]:
    a, b = matrix(rows, n), matrix(columns, n)
    print(rows, columns, n, text(product(a, b)), text(turned(a, b)), text(some(a, b, 0, rows)), text(some_second(a, b, rows // 3, rows)), text([times(a, b[0])]), text([times(b, a[0])]))

# numbers that are none, infinite, or zero with a sign
a, b = matrix(9, 20), matrix(12, 20)
a[1][3] = math.nan
a[2][4] = math.inf
b[5][4] = 0.0
b[6][4] = -math.inf
a[3] = [-0.0] * 20
b[7] = [0.0] * 20
b[8] = [-0.0] * 20
for row in product(a, b): print(" ".join(repr(x) for x in row))
for row in turned(a, b)[3:5]: print(" ".join(repr(x) for x in row))

# different lengths: zip() ends with the shorter list, an index does not
a, b = matrix(9, 20), matrix(12, 30)
print(text(product(a, b)), text(product(b, a)), text(some(a, b, 0, 9)), text(some_second(b, a, 0, 12)))
b[3] = b[3][:18]
print(text(product(a, b)), text(product(b, a)))
for k in range(4):
    try: print(text(some(a, b, 0, 9) if k == 0 else some(b, a, 0, 12) if k == 1 else some_second(a, b, 0, 9) if k == 2 else some_second(b, a, 0, 12)))
    except IndexError as e: print(k, "IndexError", e)
b[3] = []
print(text(product(a, b)), text([times(b, a[0])]))
b[0] = []
print(text(product(a, b)), text(product(b, a)))

# places in front of the list and behind it
a, b = matrix(9, 20), matrix(12, 20)
print(text(some(a, b, -3, 4)), text(some(a, b, 5, 5)), text(some(a, b, 7, 2)))
try: print(text(some(a, b, 5, 10)))
except IndexError as e: print("IndexError", e)
print(product([], b), text(product(a, [])), times([], a[0]))

# what the loops leave behind, and lists that grow while they are used
def after(a: list[list[float]], columns: list[list[float]]):
    out: list[list[float]] = [[1.0]]
    last: list[float] = []
    for row in a:
        out.append([dot(row, c) for c in columns])
    print(len(out), out[0], row is a[-1])
    for c in columns: last.append(dot(a[0], c))
    print(len(last), c is columns[-1], last == out[1])
    for c in columns: last.append(dot(a[1], c))
    print(len(last), last[len(columns):] == out[2])
after(a, b)
def grows(columns: list[list[float]]):
    x = columns[2]
    for c in columns: x.append(dot(c, c))
    print(len(x), repr(x[-1]))
    y = columns[4]
    for c in columns: y.append(dot(columns[1], c))
    print(len(y), repr(y[-1]), repr(y[-8]))
    z: list[float] = []
    columns[5] = z
    for c in columns: z.append(dot(columns[1], c))
    print(len(z), [repr(v) for v in z[4:7]])
grows(b)
