# blocks of a loop that divides: the flag for a divisor of 0 next to numbers of 64 and 32 bits, with every place of the zero, nan, inf and -0.0, and lists that are the same one
def few(x: list[float], y: list[float], out: list[float]) -> str:
    try:
        for k in range(8): out[k] = x[k] / y[k] + 1.0
    except ZeroDivisionError as e: return f"{e} {out}"
    return str(out)
def few4(x: list[float], y: list[float], out: list[float]) -> str:
    try:
        for k in range(4):
            d = x[k] - y[k]
            out[k] = 1.0 / (d * d)
    except ZeroDivisionError as e: return f"{e} {out} {k} {d}"
    return f"{out} {k} {d}"
def many(x: list[float], y: list[float], out: list[float]) -> str:
    s = 0.0
    try:
        for k in range(len(x)):
            q = x[k] / y[k]
            out[k] = q * q
            s += q
    except ZeroDivisionError as e: return f"{e} {s} {0.5 + sum(out)}"
    return f"{s} {0.5 + sum(out)}"
def ints(x: list[int], y: list[int], out: list[int]) -> str:
    try:
        for k in range(len(x)): out[k] = x[k] // y[k] + x[k] % y[k]
    except (ZeroDivisionError, OverflowError) as e: return f"{e} {0.5 + sum(out)}"
    return str(0.5 + sum(out))
def mixed(x: list[int], y: list[int], out: list[float]) -> str:
    try:
        for k in range(len(x)): out[k] = x[k] / y[k]
    except ZeroDivisionError as e: return f"{e} {0.5 + sum(out)}"
    return str(0.5 + sum(out))
def few_ints(x: list[int], y: list[int], out: list[int]) -> str:
    try:
        for k in range(8): out[k] = x[k] // y[k]
    except ZeroDivisionError as e: return f"{e} {out}"
    return str(out)
def twice(x: list[float], y: list[float], z: list[float], out: list[float]) -> str:
    try:
        for k in range(8):
            a = x[k] / y[k]
            b = a / z[k]
            out[k] = a - b
    except ZeroDivisionError as e: return f"{e} {out}"
    return str(out)
def main():
    inf, nan = float("inf"), float("nan")
    base = [1.5, -2.5, 3.0, -0.0, inf, nan, 1e308, 5e-324]
    div = [2.0, inf, -inf, 4.0, 1e-300, 3.0, 0.1, -3.0]
    for at in range(-1, 8):
        for zero in [0.0, -0.0]:
            y = div[:]
            if at >= 0: y[at] = zero
            print(at, few(base, y, [9.0] * 8), few4(base, y, [9.0] * 8), few4(y, y, [9.0] * 8))
            print(twice(base, div, y, [9.0] * 8), twice(base, y, div, [9.0] * 8))
            a = base[:]
            print(few(a, y, a), few(y, y, y))
    for n in [0, 1, 7, 8, 63, 64, 65, 130, 200]:
        for at in [-1, 0, 5, 63, 64, 129, n - 1]:
            x, y = [i / 3 - 4 for i in range(n)], [i * 0.25 + 1 for i in range(n)]
            p, q = [i * 7 - 90 for i in range(n)], [(i % 13 + 1) * (-1) ** i for i in range(n)]
            if 0 <= at < n: y[at], q[at] = 0.0, 0
            print(n, at, many(x, y, [0.5] * n), ints(p, q, [1] * n), mixed(p, q, [0.5] * n), few_ints(p, q, [3] * 8) if n > 7 else "")
main()
