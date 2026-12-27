# Loops that are carried out in blocks of rounds: what a condition hides, what an error leaves behind, and what an append sees
import math


# the value that is appended is that of the end of the round, not that of the store in front of it
def late_append(c: list[float], b: list[float], xs: list[float]) -> None:
    for j in range(len(c)):
        s = 1.0 / b[j]
        c[j] = s
        s = 7.0
        xs.append(s)


def late_twice(c: list[float], b: list[float], xs: list[float], ys: list[float]) -> None:
    for j in range(len(c)):
        s = b[j] * 2.0
        xs.append(s)
        c[j] = s
        s = s + 1.0
        ys.append(s)


def early_append(c: list[float], b: list[float], xs: list[float]) -> None:
    for j in range(len(c)):
        s = b[j] * 3.0
        xs.append(s)
        c[j] = s + 1.0


# the element is there only when the condition says so
def hidden(w: list[float], v: list[float], n: int) -> None:
    for j in range(n):
        if n <= len(w):
            for x in v:
                w[j] += x


def hidden_beside(w: list[float], v: list[float], d: list[float], n: int) -> None:
    for j in range(n):
        if n <= len(w):
            for x in v:
                w[j] += x
        d[j] = 1.0


def hidden_by_place(w: list[float], v: list[float], d: list[float], n: int) -> None:
    for j in range(n):
        if j < len(w):
            for x in v:
                w[j] += x
        d[j] = 1.0


def hidden_below(w: list[float], v: list[float], n: int, k: int) -> None:
    for j in range(n):
        if j >= k:
            for x in v:
                w[j - k] += x


def hidden_row(w: list[list[float]], r: int, v: list[float], n: int) -> None:
    for j in range(n):
        if r < len(w) and n <= len(w[r]):
            for x in v:
                w[r][j] += x


# an error in a loop that only ends when its variables go on
def index_in_while(c: list[float], z: list[float], m: int) -> None:
    for j in range(len(c)):
        s = 0.0
        i = 0
        while i < m:
            for k in range(2):
                s += z[i] * c[j]
                i += 1
        c[j] = s


def division_in_while(c: list[float], d: float) -> None:
    for j in range(len(c)):
        s = 0.0
        x = 100.0
        while x > 1.0:
            s += c[j] * x
            x = x / d
        c[j] = s


def division_for_ever(c: list[float], d: float) -> None:
    for j in range(len(c)):
        s = 0.0
        x = d
        while True:
            s += c[j] / x
            x -= 1.0
        c[j] = s


def root_in_while(c: list[float], d: float) -> None:
    for j in range(len(c)):
        x = d
        s = 0.0
        while s < 50.0:
            s += math.sqrt(x) + 1.0
            x -= 1.0
        c[j] = s


# the error is in front of the loop that then never ends, or has a limit that means nothing
def division_before_while(c: list[float], d: float) -> None:
    for j in range(len(c)):
        x = 100.0 / d
        s = 0.0
        while x > 1.0:
            s += c[j] * x
            x = x * 0.5
        c[j] = s


def division_before_for(c: list[float], a: int, d: int) -> None:
    for j in range(len(c)):
        n = a // d
        s = 0.0
        for k in range(n):
            s += c[j] * k
        c[j] = s


def number_before_for(c: list[float], a: float, d: float) -> None:
    for j in range(len(c)):
        n = int(a / d)
        s = 0.0
        for k in range(n):
            s += c[j] * k
        c[j] = s


def index_before_while(c: list[float], limits: list[float], at: int) -> None:
    for j in range(len(c)):
        x = limits[at]
        s = 0.0
        while x > 1.0:
            s += c[j] * x
            x -= 1.0
        c[j] = s


# a length that every value reads, of a list that grows meanwhile
def value(a: list[float], b: list[float], w: int) -> float:
    s = 0.0
    for x, y in zip(a, b):
        s += (x - y) * w
    return s


def rows_of(out: list[list[float]], same: list[list[float]], rows: list[list[float]], cols: list[list[float]]) -> None:
    for r in rows:
        out.append([value(r, c, len(same)) for c in cols])


def row_of(out: list[float], same: list[float], r: list[float], cols: list[list[float]]) -> None:
    for c in cols:
        out.append(value(r, c, len(same)))


def first_of(out: list[list[float]], same: list[list[float]], rows: list[list[float]], cols: list[list[float]]) -> None:
    for r in rows:
        out.append([value(r, c, int(same[-1][0])) for c in cols])


def main() -> None:
    for n in [1, 5, 8, 9, 16, 31, 64, 65, 200]:
        c, b = [0.0] * n, [float(i + 1) for i in range(n)]
        xs: list[float] = []
        ys: list[float] = []
        late_append(c, b, xs)
        print(n, len(xs), sum(xs), sum(c))
        xs.clear()
        late_twice(c, b, xs, ys)
        print(n, sum(xs), sum(ys), sum(c))
        xs.clear()
        early_append(c, b, xs)
        print(n, sum(xs), sum(c), xs[-1], c[-1])
    for n in [9, 64, 90, 5000]:
        w, d = [0.5] * 9, [0.0] * n
        hidden(w, [1.0] * 40, n)
        hidden_beside(w, [1.0] * 40, d, n)
        print(n, w, sum(d))
        hidden_by_place(w, [1.0] * 40, d, n)
        print(n, w, sum(d))
        hidden_below(w, [1.0] * 40, 9 + 70, 70)
        print(n, w)
        m = [[0.25] * 9 for _ in range(3)]
        hidden_row(m, 1, [1.0] * 40, n)
        hidden_row(m, 3, [1.0] * 40, n)
        print(n, m)
    for n in [1, 8, 9, 40]:
        for z, m in [(50, 60), (60, 60), (0, 1)]:
            c = [1.0 + i for i in range(n)]
            try:
                index_in_while(c, [0.5] * z, m)
                print("fine", c[0], c[-1])
            except IndexError:
                print("IndexError", c[0], c[-1])
        for x in [2.0, 0.0, 10.0]:
            c = [1.0 + i for i in range(n)]
            try:
                division_in_while(c, x)
                print("fine", c[0], c[-1])
            except ZeroDivisionError:
                print("ZeroDivisionError", c[0], c[-1])
        c = [1.0 + i for i in range(n)]
        try:
            division_for_ever(c, 5.0)
        except ZeroDivisionError:
            print("ZeroDivisionError", c[0], c[-1])
        for d in [4, 0]:
            for which in range(4):
                c = [1.0 + i for i in range(n)]
                try:
                    if which == 0:
                        division_before_while(c, float(d))
                    elif which == 1:
                        division_before_for(c, 100, d)
                    elif which == 2:
                        number_before_for(c, 100.0, float(d))
                    else:
                        index_before_while(c, [9.0] * d, 3)
                    print("fine", which, c[0], c[-1])
                except (ZeroDivisionError, IndexError) as e:
                    print(type(e).__name__, which, c[0], c[-1])
        for x in [100.0, 3.0]:
            c = [1.0 + i for i in range(n)]
            try:
                root_in_while(c, x)
                print("fine", c[0], c[-1])
            except ValueError:
                print("ValueError", c[0], c[-1])
    for n, k in [(3, 8), (10, 20), (1, 40)]:
        rows, cols = [[2.0 + i] * 16 for i in range(n)], [[1.0 + i] * 16 for i in range(k)]
        g: list[list[float]] = []
        rows_of(g, g, rows, cols)
        h: list[list[float]] = []
        rows_of(h, rows, rows, cols)
        print([r[0] for r in g], g[-1][-1], [r[0] for r in h], h[-1][-1])
        e: list[float] = []
        row_of(e, e, rows[0], cols)
        f: list[float] = []
        row_of(f, e, rows[0], cols)
        print(e, f)
        q = [[3.0]]
        first_of(q, q, rows, cols)
        print([r[0] for r in q], q[-1][-1])


main()
