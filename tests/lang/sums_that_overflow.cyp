# cypra only: overflows inside of blocks raise at the right place, and the variables have the right values then
def add(xs: list[int], s: int) -> str:
    n = 0
    x = -1
    t = 0
    try:
        for x in xs:
            t = x * 2
            s += x
            n += 1
    except OverflowError: return f"overflow {s} {n} {x} {t}"
    return f"{s} {n} {x} {t}"
def mul(xs: list[int], k: int) -> str:
    n = 0
    s = 0
    t = 5
    try:
        for x in xs:
            if x < 0: continue
            t = x
            s += x * k
            n += 1
    except OverflowError: return f"overflow {s} {n} {t}"
    return f"{s} {n} {t}"
def neg(xs: list[int]) -> str:
    s = 0
    n = 0
    try:
        for x in xs:
            s -= -x
            n += 1
    except OverflowError: return f"overflow {s} {n}"
    return f"{s} {n}"
def pick(xs: list[int]) -> str:
    s = 0
    n = 0
    try:
        for x in xs:
            n += 1
            s += abs(x)
    except OverflowError: return f"overflow {s} {n}"
    return f"{s} {n}"
def xor(xs: list[int]) -> str:
    s = 0
    n = 0
    try:
        for x in xs:
            n += 1
            s += (x ^ 2) * 2
    except OverflowError: return f"overflow {s} {n}"
    return f"{s} {n}"
top = 2 ** 62 - 1 + 2 ** 62
low = -top - 1
for n in [1, 20, 130, 1000, 3000]:
    for at in [0, n // 2, n - 1]:
        for v in [2 ** 51, 2 ** 52, 2 ** 61, 2 ** 62, top, low, low + 1, -2 ** 62, -2 ** 52]:
            xs = [i % 5 for i in range(n)]
            xs[at] = v
            print(n, at, v, "|", add(xs, 0), "|", add(xs, top - 100), "|", add(xs, low + 50), "|", mul(xs, 3), "|", mul(xs, 2 ** 40), "|", neg(xs), "|", pick(xs), "|", xor(xs))
def f(n: int) -> int:
    a = (-1073741823 - (n & 1073741823)) ^ 2
    b = (-2147483647 - (n & 2147483647)) ^ 2
    return a * b
try: print(f(-1))
except OverflowError: print("overflow")
print(f(5))
