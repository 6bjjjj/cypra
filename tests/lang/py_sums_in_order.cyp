# A sum of floats is made in the order of the program, though its values are computed several at a time (cgen/order.rs). Lengths around the
# size of a strip, conditions, zeros with a sign, numbers that are none, and errors in the middle.
from math import copysign, inf, isnan, nan, sqrt
def show(x: float) -> str: return "nan" if isnan(x) else f"{x!r}{'' if copysign(1.0, x) > 0 else ' neg'}"
def norm(i: int, j: int) -> float: return 1.0 / ((i + j) * (i + j + 1) // 2 + i + 1)
def row(u: list[float], i: int, first: float) -> float:
    total = first
    for j, x in enumerate(u): total += norm(i, j) * x
    return total
def column(u: list[float], i: int) -> float:
    total = 0.0
    for j, x in enumerate(u): total -= norm(j, i) * x
    return total
def two(n: int, k: int) -> str:
    a = b = 0.0
    for i in range(n):
        a += 1.0 / (i + k)
        b -= a_term(i) / 3
        a += i * 0.1
    return f"{show(a)} {show(b)}"
def a_term(i: int) -> float: return i * i * 0.5 + 0.1
def some(xs: list[int], first: float) -> str:
    total, less = first, first
    for x in xs:
        if x % 3 == 0: total += x * 0.1
        elif x % 3 == 1: total -= x / 7
        if x < 0: less -= x * 0.7
    return f"{show(total)} {show(less)}"
def skipped(xs: list[int], first: float) -> str:               # `continue` leaves out what follows
    a, b, n = first, first, 0
    for x in xs:
        if x % 2 == 0: a += x * 0.25
        if x > 40 or x < -70: continue
        b -= x * 0.1
        if x & 7 == 3: continue
        a += 1.0 / (x * x + 1)
        n += 1
    return f"{show(a)} {show(b)} {n}"
def none(xs: list[int], first: float) -> str:                 # nothing is ever added: a zero keeps its sign
    a, b = first, first
    for x in xs:
        if x > 1000: a += x * 0.5
        if x > 1000: b -= x * 0.5
    return f"{show(a)} {show(b)}"
def weighted(bytes_: bytes, w: list[float]) -> float:
    total = 0.0
    for i in range(len(bytes_)): total += bytes_[i] * w[i]
    return total
def flagged(on: list[bool], w: list[float]) -> float:
    total = 0.0
    for i in range(len(on)):
        if on[i]: total += w[i]
    return total
def divided(n: int, zero: int) -> str:
    total, at = 0.5, 0
    try:
        for i in range(n):
            at = i
            total += 1.0 / (i - zero)
    except ZeroDivisionError: return f"zero {at} {show(total)}"
    return f"{at} {show(total)}"
def large(xs: list[int], k: int) -> str:                      # too large for a block somewhere in the middle
    total, n = 0.0, 0
    try:
        for x in xs:
            total += (x * k + 1) * 0.25
            n += 1
    except OverflowError: return f"overflow {n} {show(total)}"
    return f"{n} {show(total)}"
def looked_at(n: int) -> str:                                 # the sum is used in the round itself: no strips
    total, top = 0.0, 0.0
    for i in range(n):
        total += (i % 7 - 3) * 0.1
        if total > top: top = total
    return f"{show(total)} {show(top)}"
def product(n: int) -> float:
    total = 1.0
    for i in range(n): total = total * 0.99 + i * 0.01
    return total
for n in (0, 1, 7, 8, 15, 16, 31, 32, 33, 63, 64, 65, 100, 127, 128, 129, 500, 1023, 1025, 1100, 3000):
    u = [1.0 + (i * 37 % 11) * 0.1 for i in range(n)]
    print(n, show(row(u, 3, 0.0)), show(row(u, 0, -0.0)), show(column(u, 5)), two(n, 1))
    xs = [(i * 7919) % 211 - 100 for i in range(n)]
    print(" ", some(xs, 0.0), some(xs, -0.0), none(xs, 0.0), none(xs, -0.0), skipped(xs, 0.0), skipped(xs, -0.0))
    print(" ", show(weighted(bytes([i * 31 % 256 for i in range(n)]), u)), show(flagged([i % 3 == 1 for i in range(n)], u)), looked_at(n), show(product(n)))
for k in (0, 5, 31, 32, 40, 200, 699, 700, 5000): print(divided(700, k))
for at in (0, 9, 32, 77, 299):
    for bad in (inf, -inf, nan, 1e308, -0.0):
        u = [0.5] * 300
        u[at] = bad
        u[299 - at] = -bad
        print(show(row(u, 1, 0.0)), show(flagged([True] * 300, u)), end=" ")
    xs = [3] * 300
    xs[at] = 2 ** 61 + 5
    print(large(xs, 1), large(xs, 2), large(xs, 3))
print(show(sum(sqrt(i) * (i % 5) for i in range(1000))), show(sum([i / 3 for i in range(1000) if i % 4 == 1])))
