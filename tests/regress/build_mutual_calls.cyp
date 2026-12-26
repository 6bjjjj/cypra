# Functions that call each other in every possible way: the search for data races takes time in proportion to their number, not to the number of paths.
def f0(xs: list[int], n: int) -> int:
    if n <= 0: return xs[0 % len(xs)]
    return f1(xs, n - 1) + f2(xs, n - 1) + f3(xs, n - 1) + f4(xs, n - 1) + f5(xs, n - 1) + f6(xs, n - 1) + f7(xs, n - 1) + f8(xs, n - 1) + f9(xs, n - 1)
def f1(xs: list[int], n: int) -> int:
    if n <= 0: return xs[1 % len(xs)]
    return f2(xs, n - 1) + f3(xs, n - 1) + f4(xs, n - 1) + f5(xs, n - 1) + f6(xs, n - 1) + f7(xs, n - 1) + f8(xs, n - 1) + f9(xs, n - 1) + f0(xs, n - 1)
def f2(xs: list[int], n: int) -> int:
    if n <= 0: return xs[2 % len(xs)]
    return f3(xs, n - 1) + f4(xs, n - 1) + f5(xs, n - 1) + f6(xs, n - 1) + f7(xs, n - 1) + f8(xs, n - 1) + f9(xs, n - 1) + f0(xs, n - 1) + f1(xs, n - 1)
def f3(xs: list[int], n: int) -> int:
    if n <= 0: return xs[3 % len(xs)]
    return f4(xs, n - 1) + f5(xs, n - 1) + f6(xs, n - 1) + f7(xs, n - 1) + f8(xs, n - 1) + f9(xs, n - 1) + f0(xs, n - 1) + f1(xs, n - 1) + f2(xs, n - 1)
def f4(xs: list[int], n: int) -> int:
    if n <= 0: return xs[4 % len(xs)]
    return f5(xs, n - 1) + f6(xs, n - 1) + f7(xs, n - 1) + f8(xs, n - 1) + f9(xs, n - 1) + f0(xs, n - 1) + f1(xs, n - 1) + f2(xs, n - 1) + f3(xs, n - 1)
def f5(xs: list[int], n: int) -> int:
    if n <= 0: return xs[5 % len(xs)]
    return f6(xs, n - 1) + f7(xs, n - 1) + f8(xs, n - 1) + f9(xs, n - 1) + f0(xs, n - 1) + f1(xs, n - 1) + f2(xs, n - 1) + f3(xs, n - 1) + f4(xs, n - 1)
def f6(xs: list[int], n: int) -> int:
    if n <= 0: return xs[6 % len(xs)]
    return f7(xs, n - 1) + f8(xs, n - 1) + f9(xs, n - 1) + f0(xs, n - 1) + f1(xs, n - 1) + f2(xs, n - 1) + f3(xs, n - 1) + f4(xs, n - 1) + f5(xs, n - 1)
def f7(xs: list[int], n: int) -> int:
    if n <= 0: return xs[7 % len(xs)]
    return f8(xs, n - 1) + f9(xs, n - 1) + f0(xs, n - 1) + f1(xs, n - 1) + f2(xs, n - 1) + f3(xs, n - 1) + f4(xs, n - 1) + f5(xs, n - 1) + f6(xs, n - 1)
def f8(xs: list[int], n: int) -> int:
    if n <= 0: return xs[8 % len(xs)]
    return f9(xs, n - 1) + f0(xs, n - 1) + f1(xs, n - 1) + f2(xs, n - 1) + f3(xs, n - 1) + f4(xs, n - 1) + f5(xs, n - 1) + f6(xs, n - 1) + f7(xs, n - 1)
def f9(xs: list[int], n: int) -> int:
    if n <= 0: return xs[9 % len(xs)]
    return f0(xs, n - 1) + f1(xs, n - 1) + f2(xs, n - 1) + f3(xs, n - 1) + f4(xs, n - 1) + f5(xs, n - 1) + f6(xs, n - 1) + f7(xs, n - 1) + f8(xs, n - 1)
def main():
    out = [0] * 4
    parallel for i in range(4):
        ys = [i, i + 1]
        out[i] = f0(ys, 2)
    print(out)
main()
