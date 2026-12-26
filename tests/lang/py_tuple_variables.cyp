# Tuples in variables whose parts are only read become variables of their own: order, exceptions and swaps must stay as they are.
def log(out: list[str], s: str, v: int) -> int:
    out.append(s)
    return v
def order() -> str:
    out: list[str] = []
    a, b, c = log(out, "a", 1), log(out, "b", 2), log(out, "c", 3)
    a, b, c = b, c, a
    p = (a, b)
    p = (p[1], p[0])
    p = (p[0] + p[1], p[0] - p[1])
    return f"{a} {b} {c} {p[0]} {p[1]} {''.join(out)}"
def half_done(xs: list[int], i: int) -> str:
    p = (1, 2)
    a, b = 5, 6
    try:
        p = (xs[0], xs[i])
        a, b = xs[1], xs[i + 1]
    except IndexError: return f"{p[0]} {p[1]} {a} {b} caught"
    return f"{p[0]} {p[1]} {a} {b}"
def fib(n: int) -> int:
    a, b = 0, 1
    for _ in range(n): a, b = b, a + b
    return a
def gcd(a: int, b: int) -> int:
    while b: a, b = b, a % b
    return a
def branches(k: int) -> str:
    if k > 2: q = (k, "large")
    elif k > 0: q = (-k, "small")
    else: q = (0, "none")
    return q[1] + str(q[0])
def whole(k: int) -> tuple[int, int]:
    q = (k, k + 1)
    r = (q[0] * 2, q[1] * 2)
    return r
def nested(k: int) -> int:
    t = ((k, k + 1), [k, 7])
    t[1].append(t[0][1])
    return t[0][0] + sum(t[1])
def bubble(xs: list[int]) -> list[int]:
    for i in range(len(xs)):
        for j in range(len(xs) - 1 - i):
            if xs[j] > xs[j + 1]: xs[j], xs[j + 1] = xs[j + 1], xs[j]
    return xs
def pairs(xs: list[int]) -> list[tuple[int, int]]:
    out = []
    for i in range(1, len(xs)):
        lo, hi = min(xs[i], xs[i - 1]), max(xs[i], xs[i - 1])
        w = (lo, hi)
        if w[0] != w[1]: out.append(w)
    return out
def closure() -> list[int]:
    a, b = 1, 2
    def add(k: int) -> int: return a * k + b
    a, b = 10, 20
    return [add(k) for k in range(3)]
def steps():
    a, b = 0, 1
    while a < 50:
        yield (a, b)
        a, b = b, a + b
def channels(px: list[int], o: int, w: int, out: list[int], at: int):
    for x in range(w):
        v, i = px[o + x], at + 4 * x
        out[i], out[i + 1], out[i + 2], out[i + 3] = v & 255, v >> 8 & 255, v >> 16 & 255, v >> 24
def main():
    print(order())
    print(half_done([7, 8, 9], 1), "|", half_done([7, 8, 9], 2), "|", half_done([7], 4))
    print([fib(n) for n in (0, 1, 2, 10, 80)], gcd(1071, 462), gcd(17, 5))
    print(branches(5), branches(1), branches(-3), whole(4), nested(3))
    print(bubble([5, 3, 9, 1, 1, 7]), pairs([3, 1, 1, 8, 2]), closure())
    print([a * b for a, b in steps()])
    out = [0] * 44
    channels([0x01020304 * k for k in range(12)], 1, 10, out, 3)
    print(out)
    try: channels([1] * 12, 0, 12, out, 3)
    except IndexError: print("index", out[-5:])
    x = y = 3
    x, y = y + 1, x - 1
    print(x, y)
main()
