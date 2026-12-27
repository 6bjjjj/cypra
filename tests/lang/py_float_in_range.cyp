# A float is in a range only when it is a whole number that the range has.
nan = float("nan")
inf = float("inf")


def tests(x: float, a: int, b: int) -> list[bool]:
    return [x in range(b), x in range(a, b), x not in range(a, b), x in range(a, a), x in range(b, a), x in (1.0, 2.5, 3.0)]


def ints(k: int, a: int, b: int) -> list[bool]:
    return [k in range(b), k in range(a, b), k not in range(a, b), k in range(a, b, 2), k in range(b, a, -1), k in range(b, a, -3)]


def main() -> None:
    x = 2.5
    print(x in range(5), 2.5 in range(5), 2.0 in range(5))
    for v in (0.0, -0.0, 0.5, 2.0, 2.5, 3.0, 4.0, 4.999, 5.0, -1.0, -1.5, 1e300, nan, inf, -inf):
        print(v, tests(v, 1, 5), tests(v, -2, 4))
    for k in range(-3, 7):
        print(k, ints(k, 1, 5), ints(k, -2, 4), (k > 0) in range(1, 3))
    n = 0
    for i in range(20):
        if i / 2 in range(3, 8):
            n += 1
    print(n, [i / 4 for i in range(20) if i / 4 in range(1, 4)])


main()
