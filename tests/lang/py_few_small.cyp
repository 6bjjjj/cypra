# small lists of numbers that a function makes once, and loops of few known turns over them: aliases, closures, threads, recursion, generators, errors in the middle, values read after the loop
import threading
class Box:
    v: list[float]
    def __init__(self, v: list[float]): self.v = v
def alias() -> str:
    a = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
    b = a
    c = a[:]
    for k in range(8): b[k] = a[7 - k] * 2.0
    for k in range(8):
        a[k] = b[k] + 1.0
        c[k] = a[k] + b[k]
    return f"{a} {b} {c} {k}"
def shifted() -> str:
    a = [1.0, 2.0, 3.0, 4.0, 5.0, 6.0, 7.0, 8.0]
    for k in range(4): a[k + 4] = a[k] + a[k + 1]
    for k in range(1, 8): a[k] = a[k - 1] + a[k]
    for k in range(7): a[k] = a[k + 1] - a[k]
    return str(a)
def kept() -> Box:
    a = [0.5, 1.5, 2.5, 3.5]
    b = Box(a)
    for k in range(4): a[k] /= 0.5
    return b
def closure() -> str:
    a, n = [1.0, -0.0, float("inf"), float("nan")], 0
    def f(x: float):
        nonlocal n
        for k in range(4): a[k] = a[k] * x
        n += 1
    f(2.0)
    f(-1.0)
    return f"{a} {n}"
def recursive(d: int) -> float:
    a = [1.0 * d, 2.0, 3.0, 4.0]
    b = [0.0] * 4
    for k in range(4): b[k] = a[k] * a[k] + d
    r = recursive(d - 1) if d > 0 else 0.0
    for k in range(4): r += b[k] - a[k] / 3.0
    return r
def steps(n: int):
    a = [1, 2, 3, 4, 5, 6, 7, 8]
    for i in range(n):
        for k in range(8): a[k] = a[k] * 3 + i
        yield a[i % 8]
        yield sum(a)
def limits() -> str:
    a = [9223372036854775807, 1, -9223372036854775807, 5]
    b = [1, -1, 3, 4]
    try:
        for k in range(4): b[k] = a[3 - k] - b[k] * 2
    except OverflowError as e: return "too large"
    return str(b)
def short_list(n: int) -> str:
    a, b = [1.0] * n, [2.0] * 8
    try:
        for k in range(8): b[k] = a[k] / 4.0
    except IndexError as e: return f"{e} {b} {k}"
    return str(b)
def after(x: list[float], y: list[float]) -> str:
    d, k = -1.0, -1
    for k in range(8):
        d = x[k] - y[k]
        x[k] = 1.0 / (d + 0.5)
    for k in range(8):
        e = x[k] + 1.0
        y[k] = e * e
    if x[0] > 0.0:
        for k in range(6): x[k] = y[k] + d
    return f"{d} {e} {k} {x} {y}"
def twice_same(x: list[float]) -> str: return after(x, x)
def grown() -> str:
    a = [1.0, 2.0, 3.0, 4.0]
    for k in range(4): a[k] += 0.25
    a.append(5.0)
    for k in range(5): a[k] *= 2.0
    a.extend(a)
    del a[1]
    return str(a)
def main():
    print(alias(), shifted(), kept().v, closure())
    print(recursive(20), list(steps(9)), limits(), short_list(8), short_list(5), short_list(0))
    print(after([i / 3 for i in range(8)], [i / 7 for i in range(9)]), twice_same([1.0, 2.0, -0.0, 4.0, 5.0, 6.0, 7.0, 8.0]), grown())
    sums = [1.0, 2.0, 3.0, 4.0]
    got = [0.0] * 6
    def work(t: int):
        own = [1.0 * t, 2.0, 3.0, 4.0]
        for _ in range(2000):
            for k in range(4): own[k] = own[k] * 0.5 + sums[k]
        got[t] = sum(own)
    ts = [threading.Thread(target=work, args=(t,)) for t in range(6)]
    for t in ts: t.start()
    for t in ts: t.join()
    for k in range(4): sums[k] = sums[k] + got[k]
    print(got, sums)
main()
