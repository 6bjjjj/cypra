# What a loop leaves behind when one of its rounds raises, and which of several errors comes first, also when many rounds run at the same time. And one element under two names.


def kept_sum(w: list[float], y: list[float], z: list[float], m: int) -> None:
    for j in range(len(w)):
        s = 0.0
        for k, x in enumerate(y):
            w[j] += x
            s += z[k * m]
        w[j] += s


def two_errors(a: list[float], b: list[float], c: list[float], z: list[float], m: int) -> None:
    for j in range(len(c)):
        t = a[j] / b[j]
        s = 0.0
        for k in range(20):
            s += z[k * m]
        c[j] = t + s


def counters(c: list[float], z: list[float], n: int, m: int) -> str:
    j, k = -1, -1
    try:
        for j in range(len(c)):
            s = 0.0
            for k in range(n):
                s += z[k * m] * c[j]
            c[j] = s
    except IndexError:
        return f"IndexError {j} {k}"
    return f"{j} {k}"


def limits(c: list[float], lens: list[int], z: list[float], i: int) -> None:
    for j in range(len(c)):
        c[j] = c[j] + 1.0
        s = 0.0
        for k in range(lens[i]):
            s += z[k] * 0.5
        c[j] += s


def same_divisor(c: list[float], v: list[float], d: float) -> None:
    for j in range(len(c)):
        s = c[j]
        for x in v:
            q = x / d
            s += q
        c[j] = s


def named_row(c: list[list[float]], v: list[float], d: list[float], i: int) -> None:
    for j in range(len(d)):
        row = c[i]
        for x in v:
            row[j] += x
        d[j] = c[i][j]


def named_after(c: list[list[float]], v: list[float], n: int, i: int) -> None:
    for j in range(n):
        row = c[i]
        for x in v:
            row[j] += x
        c[i][j] = 0.5


def named_list(w: list[float], v: list[float], d: list[float]) -> None:
    for j in range(len(d)):
        out = w
        for x in v:
            out[j] += x
        d[j] = w[j]


def named_twice(c: list[list[float]], v: list[float], n: int, i: int) -> None:
    for j in range(n):
        row = c[i]
        for k in range(len(v)):
            row[j] += v[k]
        for k in range(len(v)):
            c[i][j] -= v[k] * 0.25


def named_matrix(ms: list[list[list[float]]], n: int, d: float) -> None:
    for j in range(n):
        m = ms[0]
        m[j][0] = m[j][0] / d


def named_matrix_again(ms: list[list[list[float]]], q: list[list[float]], n: int, d: float) -> int:
    m = [[0.0] for i in range(n)]
    size = len(m)
    for j in range(1, n):
        m = ms[0]
        m[j][0] = q[j - 1][0] / d + 1.0
    return size


def main() -> None:
    for n in (5, 9, 64, 65, 200):
        w = [0.25] * n
        try:
            kept_sum(w, [1.0] * 40, [0.5] * 50, 3)
        except IndexError:
            print("IndexError")
        print(w[:3], w[-1])
        kept_sum(w, [1.0] * 40, [0.5] * 50, 1)
        print(w[:3], w[-1])
        for zero in (0, n // 2, n):
            for m in (1, 3):
                b = [2.0] * n
                if zero < n:
                    b[zero] = 0.0
                c = [0.0] * n
                try:
                    two_errors([1.0] * n, b, c, [0.5] * 20, m)
                except ZeroDivisionError:
                    print("ZeroDivisionError", end=" ")
                except IndexError:
                    print("IndexError", end=" ")
                print(zero, m, sum(c))
        c = [1.0] * n
        print(counters(c, [0.5] * 30, 30, 1), sum(c), counters(c, [0.5] * 30, 40, 1), sum(c), counters(c, [0.5] * 30, 20, 2), sum(c))
        for i in (0, 1, 7):
            try:
                limits(c, [30, 40], [0.25] * 30, i)
            except IndexError:
                print("IndexError", end=" ")
            print(i, sum(c), c[0])
        for d in (4.0, 0.0):
            try:
                same_divisor(c, [1.0] * 40, d)
            except ZeroDivisionError:
                print("ZeroDivisionError", end=" ")
            print(d, sum(c))
        g = [[1.0] * n, [2.0] * n]
        e = [0.0] * n
        named_row(g, [0.5] * 40, e, 0)
        print(sum(e), sum(g[0]))
        named_twice(g, [0.5] * 40, n, 1)
        named_list(g[0], [0.25] * 40, e)
        print(sum(e), sum(g[0]))
        named_after(g, [0.5] * 40, n, 0)
        print(sum(g[0]))
        print(sum(g[1]))
        h = [[float(i)] for i in range(n)]
        named_matrix([h], n, 2.0)
        print(h[-1], sum(x[0] for x in h))
        print(named_matrix_again([h], h, n, 2.0), h[-1], sum(x[0] for x in h))


main()
