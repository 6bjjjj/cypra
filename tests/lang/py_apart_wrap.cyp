# A place below 0 counts from the end of a list: two rounds with different numbers may mean the same element. Rounds that look independent are not then.


def same(c: list[float], b: list[list[float]], lo: int, hi: int, n: int) -> None:
    for j in range(lo, hi):
        s = c[j]
        for k in range(n):
            s = s * 0.5 + b[k][j]
        c[j] = s


def turned(c: list[float], b: list[list[float]], lo: int, hi: int, n: int) -> None:
    for j in range(hi - 1, lo - 1, -1):
        s = c[j]
        for k in range(n):
            s = s * 0.5 + b[k][j]
        c[j] = s


def moved(c: list[float], b: list[list[float]], by: int, m: int, n: int) -> None:
    for j in range(m):
        s = c[j - by]
        for k in range(n):
            s = s * 0.5 + b[k][j - by]
        c[j - by] = s


def rows(c: list[list[float]], b: list[list[float]], lo: int, hi: int, n: int) -> None:
    for j in range(lo, hi):
        s = c[1][j]
        for k in range(n):
            s = s * 0.5 + b[k][j] * c[1][j]
        c[1][j] = s


def own_rows(c: list[list[float]], b: list[float], lo: int, hi: int, n: int) -> None:
    for j in range(lo, hi):
        s = c[j][2]
        for k in range(n):
            s = s * 0.5 + b[k]
        c[j][2] = s


def plain(c: list[float], b: list[float], lo: int, hi: int) -> None:
    for j in range(lo, hi):
        c[j] = c[j] * 0.5 + b[j]


def flat(c: list[float], b: list[float], lo: int, hi: int, n: int) -> None:
    for i in range(lo, hi):
        for j in range(n):
            c[i * n + j] = c[i * n + j] * 0.5 + b[j]


def main() -> None:
    for m in (3, 5, 8, 11, 16, 33):
        n = 12
        for lo, hi in ((-m, m), (-m, 0), (-2, m - 1), (-1, m), (0, m), (-m + 1, 2)):
            b = [[float((i * 7 + j * 5) % 11) for j in range(m)] for i in range(n)]
            for way in range(4):
                c = [float(j + 1) for j in range(m)]
                if way == 0:
                    same(c, b, lo, hi, n)
                elif way == 1:
                    turned(c, b, lo, hi, n)
                elif way == 2:
                    if hi - lo <= m:
                        moved(c, b, -lo, hi - lo, n)
                else:
                    plain(c, b[1], lo, hi)
                print(m, lo, hi, way, c)
            d = [[float(i + j) for j in range(m)] for i in range(3)]
            rows(d, b, lo, hi, n)
            print(m, lo, hi, "rows", d)
            d = [[float(i + j) for j in range(3)] for i in range(m)]
            own_rows(d, [1.0, 2.0, 0.5, 4.0] * 3, lo, hi, n)
            print(m, lo, hi, "own", d)
            f = [float(i) for i in range(m * 4)]
            flat(f, [1.0, 2.0, 0.5, 4.0], lo, hi, 4)
            print(m, lo, hi, "flat", f)


main()
