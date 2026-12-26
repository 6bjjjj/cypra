# A power of finite floats that does not fit in a float raises OverflowError; a product is inf. The text of the error is another one on each system.
import math
inf, nan = float("inf"), float("nan")
def power(x: float, y: float) -> str:
    try: return str(x ** y)
    except (OverflowError, ZeroDivisionError) as e: return type(e).__name__
def square(x: float) -> str:
    try: return str(x ** 2)
    except OverflowError as e: return type(e).__name__
def cube(x: float) -> str:
    try: return str(x ** 3)
    except OverflowError as e: return type(e).__name__
def inverse(x: float) -> str:
    try: return str(x ** -1)
    except (OverflowError, ZeroDivisionError) as e: return type(e).__name__
def total(a: list[float], b: list[float]) -> str:
    s = 0.0
    try:
        for i in range(len(a)): s += (a[i] - b[i]) ** 2
    except OverflowError: return f"too large {s}"
    return str(s)
def stored(a: list[float], out: list[float]) -> str:
    try:
        for i in range(len(a)): out[i] = a[i] ** 2 + 1.0
    except OverflowError: return f"too large {out.count(-1.0)} {out[-1]}"
    return f"{sum(out)}"
def squares(a: list[float]) -> str:
    try: return str(sum([x ** 2 for x in a]))
    except OverflowError: return "too large"
def main():
    xs = [0.0, -0.0, 1.0, -1.0, 2.0, 10.0, 1e154, 1.4e154, -1.4e154, 1e200, -1e200, 1e308, 5e-324, -1e-310, 1e-200, inf, -inf, nan]
    for x in xs:
        print(x, x * x, square(x), cube(x), inverse(x), [power(x, y) if x >= 0 or y != 1.5 or x != x else "-" for y in (0.0, 1.0, 2.0, 3.0, -1.0, -2.0, 400.0, 401.0, -400.0, 1.5, inf, -inf, nan)])
    print(2 ** 0.5 > 1.4, 10.0 ** 308, power(10.0, 309.0), power(2.0, 1023.0), power(2.0, 1024.0), pow(3.0, 2), math.sqrt(1e300))
    for n in (3, 40, 1000):
        a = [i * 0.5 for i in range(n)]
        for at, v in ((0, 1.0), (n - 1, 1e200), (n // 2, -1e160), (1, inf), (2, nan), (n // 2, 1e154)):
            b = a[:]
            b[at] = v
            print(n, at, v, total(b, a), stored(b, [-1.0] * n), squares(b))
main()
