# `x ** 0.5` is the square root, `x ** 2` a product and `x ** -1` a quotient, wherever the exponent comes from
# CPython calls pow, whose last digit is another one in about 1 of 1200 results (and other ones on Windows than on Linux): so this test has its own results
from math import sqrt, inf, nan, isnan

def text(x): return "nan" if isnan(x) else str(x)

def power(a: float, b: float) -> float: return a ** b

def distance(p, q):
    s = 0.0
    for i in range(len(p)): s += (p[i] - q[i]) ** 2
    return s ** 0.5

def roots(xs):
    return [x ** 0.5 for x in xs]

def lengths(xs, ys):
    out = [0.0] * len(xs)
    for i in range(len(xs)): out[i] = (xs[i] * xs[i] + ys[i] * ys[i]) ** 0.5
    return out

def main():
    for x in [0.0, -0.0, 1.0, 4.0, 2.25, 1e150, 5e-324, 1e-310, inf, -inf, nan]:
        print(text(x ** 0.5), text(power(x, 0.5)), text(x ** 2), text(power(x, 2.0)))
    for x in [1.0, -4.0, 0.125, inf, -inf, nan]: print(text(x ** -1), text(power(x, -1.0)))
    # the same digits by every way
    x, different = 0.37, 0
    for i in range(20000):
        x = (x * 1103.515245 + 0.12345) % 50.0
        r = x ** 0.5
        if r != sqrt(x) or power(x, 0.5) != r or pow(x, 0.5) != r or x ** 2 != x * x or power(x, 2.0) != x * x or power(x, -1.0) != 1.0 / x: different += 1
        y = x
        y **= 0.5
        if y != r: different += 1
    print(different)
    print(distance([1.0, 2.0, 3.0], [4.0, 6.0, 3.0]), 9 ** 0.5, 16 ** 0.5 + 1, (2 + 2) ** (1 / 2))
    print(roots([0.0, -0.0, 1.0, 9.0, 16.0, 25.0, 36.0, 49.0, 64.0, inf, 0.25]))
    print(lengths([3.0, 5.0, 8.0, 7.0, 0.0, -0.0, 20.0, 12.0, 9.0], [4.0, 12.0, 15.0, 24.0, 0.0, -0.0, 21.0, 35.0, 40.0]))
    for xs in [[4.0] * 20 + [-1.0], [-inf, 4.0, -inf], [-0.0] * 9]:
        try: print(roots(xs))
        except ValueError as e: print("ValueError")
    try: print(power(-2.0, 0.5))
    except ValueError as e: print("ValueError")
    for b in [-1.0, -0.5]:
        try: print(power(0.0, b))
        except ZeroDivisionError as e: print("ZeroDivisionError")

main()
