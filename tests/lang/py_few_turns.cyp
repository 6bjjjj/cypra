# Loops with few turns, as many as the program says: all of them side by side, see compiler/src/cgen/apart.rs and after.rs
from math import sqrt

def pairs(x: list[float], y: list[float], m: list[float], steps: int) -> list[float]:
    fx, fy, gx, gy = [0.0] * 8, [0.0] * 8, [0.0] * 8, [0.0] * 8
    for _ in range(steps):
        for k in range(8):
            dx, dy = x[k] - y[k], x[k] + y[k]
            d2 = dx * dx + dy * dy
            near = 1.0 / (d2 * sqrt(d2))
            fx[k], fy[k] = dx * m[k] * near, dy * m[k] * near
            gx[k], gy[k] = dx * near, dy * near
        for k in range(8):
            dx = fx[k] - gx[k]
            x[k] += dx
            y[k] += fy[k] - gy[k]
    return x + y + fx + gy

# the variables of the last turn are needed: k, d and the one that only the loop sets
def used_after(x: list[float], y: list[float]) -> str:
    q = [0.0] * 8
    d = -1.0
    for k in range(8):
        d = x[k] / y[k]
        q[k] = d
    return f"{k} {d} {sum(q)}"

# read at the beginning of the next round of the outer loop, before it is set again
def next_round(x: list[float], y: list[float], n: int) -> list[float]:
    q, seen = [0.0] * 5, []
    d = 0.5
    for i in range(n):
        seen.append(d)
        for k in range(5):
            d = x[k] / (y[k] + i)
            q[k] = d + i
    return q + seen

# set on one way only behind the loop
def one_way(x: list[float], y: list[float], other: bool) -> float:
    q = [0.0] * 6
    d = 0.0
    for k in range(6):
        d = y[k] / x[k]
        q[k] = d
    if other: d = 100.0
    for k in range(6): q[k] += d
    return sum(q)

def in_try(x: list[float], y: list[float]) -> str:
    q = [7.0] * 8
    d = 0.0
    try:
        for k in range(8):
            d = x[k] / y[k]
            q[k] = d * 2
        d = -5.0
    except ZeroDivisionError as e:
        return f"{e}: {d} {q}"
    return f"{d} {q}"

# what a turn has stored stays there when a later one raises
def raises(x: list[float], y: list[float], out: list[float], more: list[float]):
    for k in range(8):
        out[k] = x[k] + 1
        more[k] = x[k] / y[k]

# two names for one list
def scaled(a: list[float], b: list[float], c: list[float]):
    for k in range(8):
        t = 1.0 / c[k]
        a[k] = b[k] * t
        c[k] = t + a[k]
def shifted(a: list[float], b: list[float]):
    for k in range(7):
        t = 1.0 / b[k]
        a[k + 1] = t * 0.5
        b[k] = t

def mixed(x: list[float], y: list[float], n: list[int], kind: list[int]) -> float:
    a, small = [0.0] * 16, [0.0] * 16
    zeros = 0
    for k in range(16):
        q = x[k] / y[k]
        if n[k] > 7: q = q * 0.25
        elif n[k] == 3: q = -q
        a[k] = q
        r = float(n[k]) / (y[k] * y[k])
        small[k] = r if r < 1.0 else 1.0
        kind[k] = n[k] & 3
        zeros |= n[k]
    return sum(a) * 3 + sum(small) + zeros + sum(kind)

def sums(a: list[float], b: list[float], n: int) -> list[float]:
    out = [0.0] * 8
    for j in range(8):
        s = 0.25
        for k in range(n): s += a[k * 8 + j] * b[k]
        out[j] = s / b[j]
    return out

def sizes(x: list[float], y: list[float]) -> list[float]:
    out = [0.0] * 130
    for k in range(1): out[k] += x[k] / y[k]
    for k in range(2): out[k] += x[k] / y[k]
    for k in range(3): out[k] += x[k] / y[k]
    for k in range(4): out[k] += x[k] / y[k]
    for k in range(5): out[k] += x[k] / y[k]
    for k in range(3, 10): out[k] += x[k] / y[k]
    for k in range(-2, 2): out[k + 4] += x[k + 2] / y[k + 3]
    for k in range(63): out[k] += x[k] / y[k]
    for k in range(64): out[k] += x[k] / y[k]
    for k in range(65): out[k] += x[k] / y[k]
    for k in range(4, 4): out[k] += 1 / x[k]
    for k in range(9, 4): out[k] += 1 / x[k]
    for k in range(0, 16, 2): out[k] += x[k] / y[k]
    return out

# small lists of a function that runs once, given to others, under two names, and one that lives on
def turn(a: list[float], out: list[float]): out[0], out[1], out[2], out[3] = a[1], a[2], a[3], a[0]
def total(a: list[float]) -> float: return a[0] + 2 * a[1] + 4 * a[2] + 8 * a[3]
def once(n: int) -> list[float]:
    a, b, c, keep = [1.0] * 4, [0.0] * 4, [2.0] * 4, [0.5] * 4
    flags = [False] * 8
    for i in range(n):
        for k in range(4): a[k] += k / (i + 1.0)
        turn(a, b)
        for k in range(4): c[k] = c[k] / (b[k] + 1.0) + a[k]
        flags[i & 7] = c[i & 3] > 1.5
        keep[i & 3] += total(c)
    other = a if n > 3 else b
    other[2] = -1.0
    print(a, b, c, flags, total(a), total(b))
    return keep

def main():
    x = [k * 1.25 + 0.5 for k in range(130)]
    y = [3.0 / (k + 1) + 0.1 for k in range(130)]
    m = [0.5 + k for k in range(8)]
    print(pairs(x[:8], y[:8], m, 1))
    print(pairs(x[:8], y[:8], m, 25))
    print(used_after(x, y))
    print(next_round(x, y, 4), next_round(x, y, 0))
    print(one_way(x, y, True), one_way(x, y, False))
    print(in_try(x, y))
    for bad in [0, 3, 4, 7]:
        z = y[:]
        z[bad] = 0.0
        print(in_try(x, z))
        out, more = [-1.0] * 8, [-1.0] * 8
        try:
            raises(x, z, out, more)
        except ZeroDivisionError as e:
            print(e, out, more)
        try:
            raises(x, z, out, out)
        except ZeroDivisionError as e:
            print(e, out)
    a, b, c = x[:8], y[:8], x[8:16]
    scaled(a, b, c); print(a, b, c)
    scaled(a, a, c); print(a, c)
    scaled(a, c, a); print(a, c)
    scaled(a, a, a); print(a)
    d, e = x[:8], y[:8]
    shifted(d, e); print(d, e)
    shifted(d, d); print(d)
    kind = [0] * 16
    print(mixed(x, y, [k * 5 % 11 for k in range(16)], kind), kind)
    print(sums(x, y, 12), sums(x, y, 0))
    print(sizes(x, y))
    print(once(11))
    inf = float("inf")
    print(used_after([1.0, -0.0, inf, 5e-324, 1e308, 2.0, -inf, 0.0], [inf, 3.0, 2.0, 2.0, 1e-10, -4.0, 1.0, -7.0]))
main()
