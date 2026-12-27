# Loops that store into a list and use the same list at another place. Whether their rounds depend on one another is a question of the distance between the two places, of its direction, and
# of the numbers that the program runs with. Each loop runs with numbers for both answers.


def table(n: int, m: int) -> list[list[float]]:
    return [[float((i * 7 + j * 5) % 11) * 0.25 - 1.0 for j in range(m)] for i in range(n)]


def later(c: list[float], a: list[list[float]], by: int, m: int, n: int) -> None:
    for j in range(m):
        s = c[j + by]
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s


def later_down(c: list[float], a: list[list[float]], by: int, m: int, n: int) -> None:
    for j in range(m - 1, -1, -1):
        s = c[j + by]
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s


def next_one(c: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = c[j + 1]
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s


def one_before(c: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s + c[j - 1] * 0.25


def one_before_down(c: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m - 1, -1, -1):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s + c[j - 1] * 0.25


def read_late(c: list[float], d: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s
        d[j] = c[j + 1]


def read_late_down(c: list[float], d: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m - 1, -1, -1):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        d[j] = c[j - 1]
        c[j] = s


def divided(c: list[float], d: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        d[j] = c[j + 1] / (s + 100.0)
        c[j] = s


def even_odd(c: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m // 2):
        s = c[2 * j + 1]
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[2 * j] = s


def two_stores(c: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m // 2):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[2 * j] = s
        c[2 * j + 1] = s * 2.0


def two_near(c: list[float], a: list[list[float]], by: int, m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s
        c[j + by] = s * 2.0


def flat(c: list[float], b: list[float], a: list[float], m: int, n: int) -> None:
    for i in range(n):
        for j in range(m):
            s = 0.0
            for k in range(n):
                s += a[i * n + k] * b[k * m + j]
            c[i * m + j] = s * 0.25


def flat_wide(c: list[float], b: list[float], a: list[float], cols: int, m: int, n: int) -> None:
    for i in range(n):
        for j in range(cols):
            s = 0.0
            for k in range(n):
                s += a[i * n + k] * b[k * m + j]
            c[i * m + j] = s * 0.25


def flat_in_place(c: list[float], b: list[float], a: list[float], m: int, n: int) -> None:
    for i in range(n):
        for j in range(m):
            for k in range(n):
                c[i * m + j] += a[i * n + k] * b[k * m + j] * 0.125


def path(g: list[list[float]], a: list[list[float]], m: int, n: int) -> None:
    for i in range(1, n):
        for j in range(1, m - 1):
            s = 0.0
            for k in range(n):
                s = s * 0.5 + a[k][j]
            g[i][j] = s + min(g[i - 1][j - 1], g[i - 1][j], g[i - 1][j + 1])


def path_left(g: list[list[float]], a: list[list[float]], m: int, n: int) -> None:
    for i in range(1, n):
        for j in range(1, m):
            s = 0.0
            for k in range(n):
                s = s * 0.5 + a[k][j]
            g[i][j] = s + min(g[i - 1][j], g[i][j - 1])


def front_part(c: list[float], a: list[list[float]], at: int, m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s += c[at + k] * a[k][j]
        c[j] = s * 0.25


def turned(c: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = c[m - 1 - j]
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s


def fixed(c: list[float], a: list[list[float]], at: int, m: int, n: int) -> None:
    for j in range(m):
        s = c[at]
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[j] = s


def two_cells(c: list[float], a: list[list[float]], by: int, m: int, n: int) -> None:
    for j in range(m):
        for k in range(n):
            c[j] = c[j] * 0.5 + a[k][j]
            c[j + by] += a[k][j]


def cell_and_store(c: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        c[j + m] = 1.0
        for k in range(n):
            c[j] = c[j] * 0.5 + a[k][j] * c[j + m]


def names(c: list[float], d: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        for k in range(n):
            c[j] = c[j] * 0.5 + a[k][j]
            d[j] = d[j] + a[k][j]


def grow(xs: list[float], ys: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j]
        xs.append(s)
        ys.append(s + 1.0)


def grow_long(xs: list[float], ys: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            s = s * 0.5 + a[k][j] + len(ys)
        xs.append(s)


def whole(c: list[float], b: list[float], d: list[float], a: list[list[float]], m: int, n: int) -> None:
    for j in range(m):
        s = 0.0
        for k in range(n):
            t = 1.0 if b == d else 0.5
            s += a[k][j] * t
        c[j] = s * 0.25


def rows_named(c: list[list[float]], b: list[list[float]], a: list[list[float]], i: int, m: int, n: int) -> None:
    out = c[i]
    for j in range(m):
        s = 0.0
        for k in range(n):
            row = b[k]
            s += row[j + 1] * a[k][j]
        out[j] = s * 0.25


def rows_walked(c: list[float], b: list[list[float]], m: int) -> None:
    for j in range(m):
        s = 0.0
        for row in b:
            s = s * 0.5 + row[j + 1]
        c[j] = s


def steps(c: list[float], a: list[list[float]], by: int, m: int, n: int) -> None:
    for j in range(m):
        s = c[3 * j + by]
        for k in range(n):
            s = s * 0.5 + a[k][j]
        c[3 * j] = s


def show(name: str, x: list[float]) -> None:
    print(name, len(x), " ".join(str(v) for v in x))


def main() -> None:
    for m in (5, 9, 40, 70, 150):
        n = 34 if m < 100 else 40
        a = table(n + 2, 2 * m + 2)
        base = [float((j * 3) % 13) * 0.5 for j in range(6 * m + 80)]
        for by in (0, 1, 2, 7, 8, 63, 64, 65, m, m - 1):
            if by <= 5 * m:
                c = list(base)
                later(c, a, by, m, n)
                later_down(c, a, by, m, n)
                show("later", c)
                c = list(base)
                two_near(c, a, by, m, n)
                show("two near", c)
                c = list(base)
                two_cells(c, a, by, m, n)
                show("two cells", c)
                c = list(base)
                steps(c, a, by, m, n)
                show("steps", c)
        for by in (-1, -2, -m, -63, -64):
            c = list(base)
            later(c, a, by, m, n)
            later_down(c, a, by, m, n)
            show("back", c)
        c, d = list(base), list(base)
        next_one(c, a, m, n)
        show("next", c)
        one_before(c, a, m, n)
        show("before", c)
        one_before_down(c, a, m, n)
        show("before down", c)
        read_late(c, d, a, m, n)
        show("late", d)
        read_late_down(c, d, a, m, n)
        show("late down", d)
        divided(c, d, a, m, n)
        show("divided", d)
        even_odd(c, a, m, n)
        two_stores(c, a, m, n)
        show("stores", c)
        turned(c, a, m, n)
        show("turned", c)
        for at in (0, 3, m - 1, m):
            fixed(c, a, at, m, n)
            front_part(c, a, at, m, n)
            show("fixed", c)
        cell_and_store(c, a, m, n)
        show("cell and store", c)
        for same in (False, True):
            c, d = list(base), list(base)
            if same:
                d = c
            names(c, d, a, m, n)
            show("names", c)
            whole(c, d, list(c), a, m, n)
            show("whole", c)
            xs: list[float] = []
            ys = xs if same else [0.5]
            grow(xs, ys, a, m, n)
            grow_long(xs, ys, a, m, n)
            show("grow", xs)
        few = 9
        f = [float((i * 5) % 7) * 0.25 for i in range(few * few)]
        for same in (False, True):
            for cols in (m, m + 3, 2 * m):
                b = [float((i * 3) % 11) * 0.5 for i in range((few + 2) * m)]
                c = b if same else [0.0] * ((few + 2) * m)
                flat_wide(c, b, f, cols, m, few)
                show("wide", c)
            flat(c, b, f, m, few)
            show("flat", c)
            flat_in_place(c, b, f, m, few)
            show("in place", c)
        g = table(6, m)
        path(g, a, m, 6)
        path_left(g, a, m, 6)
        for row in g:
            show("path", row)
        # two rows of the table that are one list
        g[2] = g[3]
        g[5] = g[0]
        path(g, a, m, 6)
        path_left(g, a, m, 6)
        for row in g:
            show("one list", row)
        b = table(12, m + 1)
        c2 = table(3, m + 1)
        rows_named(c2, b, a, 1, m, 12)
        show("named", c2[1])
        b[7] = c2[2]
        rows_named(c2, b, a, 2, m, 12)
        show("named", c2[2])
        rows_walked(b[4], b, m)
        rows_walked(c2[0], b, m)
        show("walked", b[4] + c2[0])


main()
