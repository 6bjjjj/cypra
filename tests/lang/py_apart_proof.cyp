# Loops that look as if their rounds had nothing to do with one another, and do: a value of the round before, a place that another round reads, two names for one
# list, a function that remembers something. The compiler may put rounds side by side only when it has proved that they are independent (cgen/apart.rs,
# cgen/tables.rs); each function here has a sister that is independent and nearly the same. CPython says what is right.
from random import Random

def matrix(rows: int, cols: int, seed: int) -> list[list[float]]:
    r = Random(seed)
    return [[r.randrange(-900, 900) / 16.0 for _ in range(cols)] for _ in range(rows)]
def code(m: list[list[float]]) -> int:
    h = len(m)
    for row in m:
        for v in row:
            for ch in repr(v): h = (h * 31 + ord(ch)) % 1000000007
    return h

# the sums themselves are independent ...
def free(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> None:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j] * 0.5
            c[i][j] = s
# ... but this one goes on where the one before has ended,
def carried(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> None:
    for i in range(n):
        s = 0.0
        for j in range(n):
            for k in range(n): s += a[i][k] * b[k][j] * 0.5
            c[i][j] = s
# this one begins with its neighbour,
def neighbour(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> None:
    for i in range(n):
        for j in range(1, n):
            s = c[i][j - 1] * 0.25
            for k in range(n): s += a[i][k] * b[k][j]
            c[i][j] = s
# this one reads what an earlier row has stored,
def row_above(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> None:
    for i in range(1, n):
        for j in range(n):
            s = c[i - 1][j] * 0.125
            for k in range(n): s += a[i][k] - b[k][j]
            c[i][j] = s
# this one reads its own row while it is written,
def own_row(a: list[list[float]], c: list[list[float]], n: int) -> None:
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += c[i][k] * a[k][j] * 0.01
            c[i][j] = s
# and this one keeps the best value so far
def best_so_far(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> None:
    for i in range(n):
        best = -1e300
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j]
            if s > best: best = s
            c[i][j] = best
def count_inside(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> int:
    seen = 0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                seen += 1
                s += a[i][k] * b[k][j] + seen
            c[i][j] = s
    return seen
def count_beside(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> int:
    seen = 0
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n):
                s += a[i][k] * b[k][j]
                seen += 1
            c[i][j] = s
            seen += 3
    return seen
def all_pairs(d: list[list[float]], n: int) -> None:
    for k in range(n):
        for i in range(n):
            for j in range(n):
                if d[i][k] + d[k][j] < d[i][j]: d[i][j] = d[i][k] + d[k][j]
def solve(low: list[list[float]], b: list[float], n: int) -> list[float]:        # x[j] needs all x before it
    x = [0.0] * n
    for j in range(n):
        s = b[j]
        for k in range(j): s -= low[j][k] * x[k] * 0.001
        x[j] = s / 3.0
    return x
def sweep(a: list[list[float]], x: list[float], n: int) -> None:                 # Gauss and Seidel: uses new values at once
    for i in range(n):
        s = 0.0
        for k in range(n): s += a[i][k] * x[k] * 0.001
        x[i] = s
def jacobi(a: list[list[float]], x: list[float], y: list[float], n: int) -> None:   # and its sister: uses the old ones
    for i in range(n):
        s = 0.0
        for k in range(n): s += a[i][k] * x[k] * 0.001
        y[i] = s
def last_one(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> float:
    s = 0.0
    for i in range(n):
        for j in range(n):
            s = 1.0
            for k in range(n): s += a[i][k] * b[k][j] * 0.5
            c[i][j] = s
    return s

def turned(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> None:       # each round has a row of its own
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j] * 0.5
            c[j][i] = s
def named(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> int:         # another name for the row, and a counter under a condition
    seen = 0
    for i in range(n):
        for j in range(n - 1, -1, -1):
            row = c[i]
            for k in range(n):
                if a[i][k] < b[k][j]: continue
                row[j] += a[i][k] * b[k][j]
                seen += 1
    return seen
def named_wrong(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int) -> None:  # the name means another row from the second half on
    row = c[0]
    for i in range(n):
        for j in range(n):
            s = row[n - 1 - j] * 0.5
            for k in range(n): s += a[i][k] * b[k][j]
            row[j] = s
            if j > n // 2: row = c[i]

def own_column(a: list[list[float]], b: list[list[float]], n: int) -> None:                         # reads column j and stores to it: free, although it is one matrix
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j] * 0.5
            b[i][j] = s
def next_column(a: list[list[float]], b: list[list[float]], n: int) -> None:                        # reads column j - 1, which the round before has changed
    for i in range(n):
        for j in range(1, n):
            s = 0.0
            for k in range(n): s += a[i][k] * b[k][j - 1] * 0.5
            b[i][j] = s
def own_place_inside(a: list[list[float]], b: list[list[float]], n: int) -> None:                   # b[k][j] is b[i][j] for k = i, in the middle of the sum
    for i in range(n):
        for j in range(n):
            for k in range(n): b[i][j] += a[i][k] * b[k][j] * 0.001
def two_stores(a: list[list[float]], c: list[list[float]], d: list[list[float]], n: int) -> None:   # d[0][j] may be what the round has just stored into c[i][j]
    for i in range(n):
        for j in range(n):
            s = 0.0
            for k in range(n): s += a[i][k] - a[k][j]
            c[i][j] = s
            d[1][j] = d[0][j] * 2.0 + s

calls = [0]
def dot(u: list[float], w: list[float]) -> float:
    s = 0.0
    for x, y in zip(u, w): s += (x - y) * x
    return s
def dot_counts(u: list[float], w: list[float]) -> float:
    calls[0] += 1
    s = 0.0
    for x, y in zip(u, w): s += (x - y) * x + calls[0]
    return s
def dot_looks(u: list[float], w: list[float], done: list[float]) -> float:
    s = float(len(done))
    for x, y in zip(u, w): s += (x - y) * x
    return s
def dot_spoils(u: list[float], w: list[float]) -> float:
    s = 0.0
    for x, y in zip(u, w): s += x * y * 0.5
    w[0] = s
    return s
def tables(a: list[list[float]], t: list[list[float]]) -> None:
    print("dot", code([[dot(row, col) for col in t] for row in a]), code([[dot_counts(row, col) for col in t] for row in a]), calls)
    out: list[list[float]] = []
    for row in a:
        line: list[float] = []
        for col in t: line.append(dot_looks(row, col, line))
        out.append(line)
    print("looks", code(out))
    grows = [x[:] for x in t]
    line = grows[0]
    for col in t: line.append(dot(line, col))          # the list that grows is one of the lists that are read
    print("grows", len(line), code([line]))
    mine = [x[:] for x in t]
    print("spoils", code([[dot_spoils(row, col) for col in mine] for row in a]), code(mine))
    same = [t[0]] * 20                                  # one column twenty times is no harm
    print("same", code([[sum(x * y - 0.5 for x, y in zip(row, col)) for col in same] for row in a]))

def main() -> None:
    for n in [3, 17, 40, 70]:
        a, b = matrix(n, n, 1), matrix(n, n, 2)
        c = matrix(n, n, 3); free(a, b, c, n); print(n, "free", code(c))
        c = matrix(n, n, 3); carried(a, b, c, n); print("carried", code(c))
        c = matrix(n, n, 3); neighbour(a, b, c, n); print("neighbour", code(c))
        c = matrix(n, n, 3); row_above(a, b, c, n); print("row above", code(c))
        c = matrix(n, n, 3); own_row(a, c, n); print("own row", code(c))
        c = matrix(n, n, 3); best_so_far(a, b, c, n); print("best", code(c))
        c = matrix(n, n, 3); print("inside", count_inside(a, b, c, n), code(c))
        c = matrix(n, n, 3); print("beside", count_beside(a, b, c, n), code(c))
        d = [[abs(v) for v in row] for row in a]; all_pairs(d, n); print("pairs", code(d))
        print("solve", code([solve(a, b[0], n)]))
        x = b[1][:]; sweep(a, x, n); print("sweep", code([x]))
        x = b[1][:]; y = [0.0] * n; jacobi(a, x, y, n); print("jacobi", code([y]))
        c = matrix(n, n, 3); print("last", last_one(a, b, c, n), code(c))
        c = matrix(n, n, 3); turned(a, b, c, n); print("turned", code(c))
        c = matrix(n, n, 3); print("named", named(a, b, c, n), code(c))
        c = matrix(n, n, 3); named_wrong(a, b, c, n); print("named wrong", code(c))
        c = matrix(n, n, 3); c[1] = c[n - 1]; turned(a, b, c, n); print("turned, one row twice", code(c))
        b4 = [row[:] for row in b]; c = matrix(n, n, 3); c[n // 2] = b4[1]; turned(a, b4, c, n); print("turned, a row of b", code(b4), code(c))
        c = matrix(n, n, 3); c[n // 2].clear()
        try: turned(a, b, c, n)
        except IndexError: print("turned, no place", code(c))
        try: print(named(a, b, c, n))
        except IndexError: print("named, no place", code(c))
        b5 = [row[:] for row in b]; own_column(a, b5, n); print("own column", code(b5))
        b5 = [row[:] for row in b]; next_column(a, b5, n); print("next column", code(b5))
        b5 = [row[:] for row in b]; own_place_inside(a, b5, n); print("own place inside", code(b5))
        c = matrix(n, n, 3); d = matrix(n, n, 4); two_stores(a, c, d, n); print("two stores", code(c), code(d))
        c = matrix(n, n, 3); d = matrix(n, n, 4); d[0] = c[n - 1]; two_stores(a, c, d, n); print("two stores, one list", code(c), code(d))
        c = matrix(n, n, 3); d = matrix(n, n, 4); d[1] = c[0]; two_stores(a, c, d, n); print("two stores, the other one", code(c), code(d))
        # two names for one list: the matrix that is read is the one that is written
        b2 = [row[:] for row in b]; free(a, b2, b2, n); print("into b", code(b2))
        a2 = [row[:] for row in a]; free(a2, b, a2, n); print("into a", code(a2))
        b3 = [row[:] for row in b]; c = matrix(n, n, 3); c[n - 1] = b3[n // 2]; free(a, b3, c, n); print("one row", code(b3), code(c))
        one = [0.0] * n; c = [one for _ in range(n)]; free(a, b, c, n); print("the same row", code(c))
        a3 = [row[:] for row in a]; jacobi(a3, a3[1], a3[2], n); print("two rows", code(a3))
        # an error in the middle: everything in front of it has been stored, and nothing behind it
        for where in [0, n // 2, n - 1]:
            short = [row[:] for row in b]; short[where].pop(); c = matrix(n, n, 3)
            try: free(a, short, c, n)
            except IndexError: print("short", where, code(c))
            c = matrix(n, n, 3); c[where].pop()
            try: print(count_beside(a, b, c, n))
            except IndexError: print("no place", where, code(c))
        tables(a, b)
main()
