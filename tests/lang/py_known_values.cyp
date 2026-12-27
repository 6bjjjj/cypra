# The compiler knows the value of an expression, but working it out does something: the call is made, the error is raised, the variable is set.
log: list[int] = []
table = [1, 2, 3]


def three(x: int) -> int:
    log.append(x)
    return 3


def zero(x: int) -> int:
    log.append(-x)
    return 0


def rounds(n: int) -> int:
    t = 0
    for i in range(n):
        for k in range(three(i)):
            t += k * i
        for k in range(zero(i), 3):
            t += k
        for k in range(0, three(i) + 1, 2):
            t += table[k % 3]
    return t


def pairs(rows: list[tuple[int, int, int]]) -> int:
    t = 0
    for r in rows:
        for k in range(three(r[0])):
            t += r[0] * k + r[1]
    return t


def index_known(xs: list[int], i: int) -> int:
    t = 0
    for k in range(3):
        t += xs[i] * 0 + k
    return t


def divisor(xs: list[int], n: int) -> int:
    t = 0
    for x in xs:
        t += x // three(x) + x % three(n) + (x & zero(x)) + (zero(x) * 7)
    return t


def walrus(n: int) -> int:
    t, y = 0, 5
    for i in range(n):
        for k in range((y := i % 4) * 0 + 3):
            t += k
        t += y
    return t


def condition(n: int) -> int:
    t = 0
    for i in range(n):
        if three(i) == 3:
            t += 1
        while zero(i) > 0:
            t += 100
        t += 5 if three(i) > 2 else 7
    return t


def main() -> None:
    print(rounds(4), log)
    log.clear()
    print(pairs([(1, 2, 3), (4, 5, 6)]), log)
    log.clear()
    print(divisor([5, 6, 7], 2), log)
    log.clear()
    print(condition(3), log, walrus(6))
    for i in (0, 2, 3, -4):
        try:
            print(index_known(table, i))
        except IndexError:
            print("IndexError")


main()
