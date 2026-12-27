# A round may read a list without naming a place in it: inside of a function, of sum(), max() or `in`, through a global or through a field. When it is the list that the rounds store into,
# they depend on one another.
kept: list[float] = [1.0, 2.0, 0.5, 0.25] * 5


class Box:
    def __init__(self, x: list[float]):
        self.x = x


def total(b: list[float]) -> float:
    t = 0.0
    for x in b:
        t += x
    return t


def first(b: list[float]) -> float:
    return b[0] * 0.5


def part(b: list[float], k: int) -> float:
    return b[k] * 0.5


def of_kept(k: int) -> float:
    return kept[k % 20] * 0.5


def of_box(b: Box, k: int) -> float:
    return b.x[k] * 0.5


def by_total(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = total(b)
            s += a[k][j] * t
        c[j] = s * 0.001


def by_sum(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            s += a[k][j] * sum(b)
        c[j] = s * 0.001


def by_max(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = max(b)
            s += a[k][j] * t
        c[j] = s * 0.01


def by_first(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = first(b)
            s += a[k][j] * t
        c[j] = s * 0.01


def by_part(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = part(b, k)
            s += a[k][j] * t
        c[j] = s * 0.01


def by_part_each(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            s += a[k][j] * part(b, k)
        c[j] = s * 0.01


def by_kept(c: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = of_kept(k)
            s += a[k][j] * t
        c[j] = s * 0.01


def by_kept_here(c: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            s += a[k][j] * kept[k]
        c[j] = s * 0.01


def by_box(c: list[float], b: Box, a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = of_box(b, k)
            s += a[k][j] * t
        c[j] = s * 0.01


def by_field(c: list[float], b: Box, a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            s += a[k][j] * b.x[k]
        c[j] = s * 0.01


def by_in(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = 1.0 if 2.5 in b else 0.5
            s += a[k][j] * t
        c[j] = 2.5 if j == 3 else s * 0.01


def by_equal(c: list[float], b: list[float], d: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = 0.0
        for k in range(n):
            t = 1.0 if b == d else 0.5
            s += a[k][j] * t
        c[j] = s * 0.01


def in_front(c: list[float], b: list[float], a: list[list[float]], n: int) -> None:
    for j in range(n):
        s = total(b)
        for k in range(n):
            s += a[k][j]
        c[j] = s * 0.01


def by_row(c: list[list[float]], b: list[list[float]], a: list[list[float]], n: int) -> None:
    for i in range(2):
        for j in range(n):
            s = 0.0
            for k in range(n):
                t = total(b[i])
                s += a[k][j] * t
            c[i][j] = s * 0.001


def by_name(c: list[list[float]], b: list[list[float]], a: list[list[float]], n: int) -> None:
    for i in range(2):
        for j in range(n):
            s = 0.0
            for k in range(n):
                row = b[k]
                s += a[k][j] * row[2]
            c[i][j] = s * 0.01


def main() -> None:
    n = 20
    a = [[float((i * 7 + j * 5) % 11) - 4.0 for j in range(n)] for i in range(n)]
    for same in (False, True):
        for way in range(15):
            b = [float((j * 3) % 7) + 0.5 for j in range(n)]
            c = b if same else [0.0] * n
            box = Box(b)
            for j in range(n):
                kept[j] = b[j]
            if same and way in (6, 7):
                c = kept
            if way == 0:
                by_total(c, b, a, n)
            elif way == 1:
                by_sum(c, b, a, n)
            elif way == 2:
                by_max(c, b, a, n)
            elif way == 3:
                by_first(c, b, a, n)
            elif way == 4:
                by_part(c, b, a, n)
            elif way == 5:
                by_part_each(c, b, a, n)
            elif way == 6:
                by_kept(c, a, n)
            elif way == 7:
                by_kept_here(c, a, n)
            elif way == 8:
                by_box(c, box, a, n)
            elif way == 9:
                by_field(c, box, a, n)
            elif way == 10:
                by_in(c, b, a, n)
            elif way == 11:
                by_equal(c, b, list(b), a, n)
            elif way == 12:
                in_front(c, b, a, n)
            else:
                m = [[float((i + j * 3) % 7) + 0.5 for j in range(n)] for i in range(n)]
                d = m if same else [[0.0] * n for i in range(2)]
                if way == 13:
                    by_row(d, m, a, n)
                else:
                    by_name(d, m, a, n)
                c = d[1]
                print(same, way, d[0])
            print(same, way, c)


main()
