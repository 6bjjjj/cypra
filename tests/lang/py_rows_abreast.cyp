# Sums of rows are computed 64 rows at a time (cgen/abreast.rs): every digit, every exception and what the variables hold afterwards must be as in Python.
import sys

def a(i: int, j: int) -> int: return (i + j) * (i + j + 1) // 2 + i + 1

def times(v: list[float]) -> list[float]:
    out = []
    for i in range(len(v)):
        s = 0.0
        for j, x in enumerate(v): s += x / a(i, j)
        out.append(s)
    return out

def turned(v: list[float]) -> list[float]:
    out = []
    for i in range(len(v)):
        s = 0.0
        for j, x in enumerate(v): s += x / a(j, i)
        out.append(s)
    return out

# rows and columns of different numbers, an unchanged whole number and float, two sums
def two(v: list[float], rows: int, k: int, w: float) -> list[float]:
    out = [w]
    for i in range(rows):
        s, t = 1.5, w
        for j, x in enumerate(v):
            d = i + k - j * 3
            s += x * d
            t -= x / (d * d + 1) - w * j
        out.append(s * 0.5 - t)
    return out

# a divisor that is 0 in one row: the rows before it are there, and the exception comes from the right one
def zero(v: list[float], rows: int, at: int, out: list[float]) -> None:
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v): s += x / (i * 7 + j - at)
        out.append(s)

# large numbers: more than 32 bits
def large(v: list[float], first: int, end: int) -> list[float]:
    out = []
    for i in range(first, end):
        s = 0.0
        for j, x in enumerate(v): s += x / ((i + j) * (i + j + 1) // 2 + i + 1)
        out.append(s)
    return out

# negative rows
def below(v: list[float]) -> list[float]:
    out = []
    for i in range(-70, 90):
        s = 0.0
        for j, x in enumerate(v): s += x * (i // 3 + j)
        out.append(s)
    return out

# the variables after the loop
def after(v: list[float], rows: int) -> tuple[int, int, float, float, int]:
    out = []
    i, j, x, s = -1, -1, -1.0, -1.0
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v): s += x / (i + j + 1)
        out.append(s)
    return i, j, x, s, len(out)

# the list that grows is the one that is read
def itself(v: list[float], w: list[float], rows: int) -> int:
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v):
            s += x / (i + j + 1)
            if j > 200: break
        w.append(s)
    return len(w)

# the same without a way out of the inner loop, for lists that end
def other(v: list[float], w: list[float], rows: int) -> None:
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v): s += x / (i + j + 1)
        w.append(s)

# stored instead of appended, into a list that may be the one that is read, or too short
def stored(v: list[float], out: list[float], rows: int) -> int:
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v): s += 1.0 / (float(i + j) * 0.5 + i + 1.0) * x
        out[i] = s
    return len(out)

def last(v: list[float], rows: int, by: int) -> tuple[list[float], int]:
    out = []
    d = -7
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v):
            d = i * by + j
            s += x * d
        out.append(1.0 / s)
    return out, d

# one list under three names, or two that are read and one that is stored into
def names(v: list[float], w: list[float], out: list[float], rows: int) -> None:
    for i in range(rows):
        s = 0.0
        for x, y in zip(v, w): s += x * y - i
        out[i] = s * 1e-3

# counters that begin next to the end of 32 bits, or reach the largest one in the middle of a row
def counted(v: list[float], rows: int) -> list[float]:
    out = []
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v, 2147483640): s += x / (i + j)
        out.append(s)
    for i in range(rows):
        s = 0.0
        for j, x in enumerate(v, 46300): s -= x / (j * j + i)
        out.append(s)
    return out

# numbers below 0 divided and shifted, a sum that is used again, a product, and results of -0.0
def signs(v: list[float], rows: int) -> list[float]:
    out = []
    for i in range(rows):
        s, t = -(i * 0.0), 1.0
        for j, x in enumerate(v):
            s = s * 0.5 - x * ((j - i * 3) // 7) + ((i - j) >> 2) - (-(i - j)) * -x
            t *= x + i
        out.append(-s / t)
    return out

# only floats, stored: that is the work of apart.rs
def squares(out: list[float], rows: int) -> None:
    for i in range(rows):
        s = 0.0
        for k in range(50): s = s * s * 0.25 + i * 0.01
        out[i] = s

def total(v: list[float]) -> str:
    h = 0
    for x in v:
        for c in repr(x): h = (h * 1000003 + ord(c)) % 1000000007
    return f"{len(v)} {h}"

def main() -> None:
    for n in (0, 1, 3, 4, 63, 64, 65, 67, 128, 200):
        v = [1.0 / (k + 1) - 0.3 * (k % 3) for k in range(n)]
        b, c = times(v), turned(v)
        print(n, total(b), total(c), b[-1:], c[:1])
        for rows in (0, 5, 64, 131):
            print(total(two(v, rows, 5, 0.1)), total(two(v, rows, 4000, 1e300)), total(two(v, rows, 1000000, 0.25)), after(v, rows))
    v = [0.5 * k - 20 for k in range(90)]
    for at in (0, 5, 450, 700, 5000, -1):
        out: list[float] = [7.0]
        try:
            zero(v, 200, at, out)
            print("fine")
        except ZeroDivisionError as e:
            print("zero", len(out))
        print(total(out))
    for first in (0, 23000, 23100, 23106, 46000, 3000000, 1):
        print(first, total(large(v, first, first + 150)))
    print(total(large(v, 1000000000, 1000000100)))
    print(total(below(v)))
    v = [float("inf"), 1.0, float("nan"), -0.0]
    print(times(v * 20)[:2], total(two(v, 70, 1, -0.0)))
    v = [1.0, 2.0]
    print(itself(v, v, 3), v)
    w: list[float] = []
    other(v, w, 100)
    print(total(w), len(v))
    v = [0.5 * k - 20 for k in range(150)]
    w = [0.0] * 150
    print(stored(v, w, 150), total(w))
    print(stored(v, v, 150), total(v))
    w = [0.0] * 90
    try: print(stored(v, w, 150))
    except IndexError: print("index", total(w))
    v = [1.0 / (k + 1) - 0.3 * (k % 3) for k in range(150)]
    w = v[:]
    names(v, v, v, 150)
    names(w, v, w, 100)
    print(total(v), total(w))
    print(total(counted(v, 130)), total(counted(v[:3], 64)))
    v = [1.0 / (k + 3) - 0.3 for k in range(9)]
    print(total(signs(v, 130)), signs([1.0, 2.0], 66)[:3])
    w = [0.0] * 100
    try: squares(w, 150)
    except IndexError: print("index", total(w))
    v = [0.5 * k - 20 for k in range(150)]
    r, d = last(v, 140, 3)
    print(total(r), d)
    try: print(last([1.0], 100, 1), "?")
    except ZeroDivisionError: print("zero")
main()
