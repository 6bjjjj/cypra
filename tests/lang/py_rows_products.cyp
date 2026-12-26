# Products of matrices as lists of rows: a kernel does them, and nobody must be able to tell.
def matrix(n: int, m: int, seed: int) -> list[list[float]]:
    out: list[list[float]] = []
    x = seed
    for i in range(n):
        row: list[float] = []
        for j in range(m):
            x = (x * 1103515245 + 12345) % 2147483648
            row.append((x % 20011 - 10005) / 773.0)
        out.append(row)
    return out
def zeros(n: int, m: int) -> list[list[float]]: return [[0.0] * m for _ in range(n)]
def total(c: list[list[float]]) -> float:
    s = 0.0
    k = 1
    for row in c:
        for x in row:
            s += x * k
            k = k % 97 + 1
    return s

def ikj(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for i in range(n):
        for k in range(m):
            x = a[i][k]
            for j in range(p): c[i][j] += x * b[k][j]
def ijk(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for i in range(n):
        for j in range(p):
            for k in range(m): c[i][j] += a[i][k] * b[k][j]
def jik(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for j in range(p):
        for i in range(n):
            for k in range(m): c[i][j] = c[i][j] + b[k][j] * a[i][k]
def jki(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for j in range(p):
        for k in range(m):
            for i in range(n): c[i][j] += a[i][k] * b[k][j]
def kij(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for k in range(m):
        for i in range(n):
            for j in range(p): c[i][j] += a[i][k] * b[k][j]
def kji(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for k in range(m):
        for j in range(p):
            for i in range(n): c[i][j] += a[i][k] * b[k][j]
def school(a: list[list[float]], b: list[list[float]], c: list[list[float]]) -> float:
    s = -1.0
    for i in range(len(a)):
        for j in range(len(b[0])):
            s = 0.0
            for k in range(len(b)): s += a[i][k] * b[k][j]
            c[i][j] = s
    return s
def started(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for j in range(p):
        for i in range(n):
            t = 0.5
            for k in range(m): t = t + a[i][k] * b[k][j]
            c[i][j] = t
def rows_kept(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int) -> float:
    x = 0.0
    k = j = -1
    ai: list[float] = []
    bk: list[float] = []
    for i in range(n):
        ai = a[i]
        ci = c[i]
        for k in range(m):
            x = ai[k]
            bk = b[k]
            for j in range(p): ci[j] += x * bk[j]
    return x + k * 100 + j * 10000 + (ai[0] if ai else 0.0) + (bk[-1] if bk else 0.0)
def left_turned(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for i in range(n):
        for k in range(m):
            for j in range(p): c[i][j] += a[k][i] * b[k][j]
def right_turned(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for i in range(n):
        for j in range(p):
            s = 0.0
            for k in range(m): s += a[i][k] * b[j][k]
            c[i][j] = s
def both_turned(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for k in range(m):
        for i in range(n):
            for j in range(p): c[i][j] += a[k][i] * b[j][k]
def a_part(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int, m: int, p: int):
    for i in range(1, n):
        for k in range(2, m):
            for j in range(3, p): c[i][j] += a[i][k] * b[k][j]
def last_values(a: list[list[float]], b: list[list[float]], c: list[list[float]], n: int):
    i = k = j = -7
    for i in range(n):
        for k in range(n):
            for j in range(n): c[i][j] += a[i][k] * b[k][j]
    print("after the loops", i, k, j)

class Matrix:
    def __init__(self, data: list[list[float]]) -> None: self.data = data
    def __matmul__(self, other: "Matrix") -> "Matrix":
        n = len(self.data)
        p = len(other.data[0])
        out = Matrix(zeros(n, p))
        for i in range(n):
            for j in range(p):
                for k in range(len(other.data)): out.data[i][j] += self.data[i][k] * other.data[k][j]
        return out

def main():
    for n, m, p in [(1, 1, 1), (3, 5, 4), (16, 16, 16), (17, 31, 9), (20, 50, 33), (64, 40, 70), (5, 300, 4), (90, 90, 90)]:
        a = matrix(n, m, 7)
        b = matrix(m, p, 9)
        at = [[a[i][k] for i in range(n)] for k in range(m)]
        bt = [[b[k][j] for k in range(m)] for j in range(p)]
        c = zeros(n, p)
        results: list[float] = []
        ikj(a, b, c, n, m, p)
        results.append(total(c))
        ijk(a, b, c, n, m, p)
        jik(a, b, c, n, m, p)
        jki(a, b, c, n, m, p)
        results.append(total(c))
        kij(a, b, c, n, m, p)
        kji(a, b, c, n, m, p)
        results.append(total(c))
        results.append(school(a, b, c))
        results.append(total(c))
        started(a, b, c, n, m, p)
        results.append(total(c))
        results.append(rows_kept(a, b, c, n, m, p))
        results.append(total(c))
        left_turned(at, b, c, n, m, p)
        results.append(total(c))
        right_turned(a, bt, c, n, m, p)
        results.append(total(c))
        both_turned(at, bt, c, n, m, p)
        results.append(total(c))
        a_part(a, b, c, n, m, p)
        results.append(total(c))
        results.append(total((Matrix(a) @ Matrix(b)).data))
        print(n, m, p, results)
    n = 24
    a = matrix(n, n, 3)
    b = matrix(n, n, 4)
    last_values(a, b, zeros(n, n), n)
    last_values(a, b, zeros(n, n), 0)
    # one row several times, in every place where that can happen
    c = [[0.0] * n] * n
    ikj(a, b, c, n, n, n)
    print("the same row in c", total(c))
    c = zeros(n, n)
    ikj([a[0]] * n, [b[1]] * n, c, n, n, n)
    print("the same row in a and b", total(c))
    c = matrix(n, n, 5)
    ikj(a, c, c, n, n, n)
    print("c is b", total(c))
    c = matrix(n, n, 5)
    ikj(c, b, c, n, n, n)
    print("c is a", total(c))
    c = zeros(n, n)
    c[5] = b[20]
    ijk(a, b, c, n, n, n)
    print("a row of b in c", total(c))
    c = zeros(n, n)
    c[23] = a[2]
    kji(a, b, c, n, n, n)
    print("a row of a in c", total(c))
    # rows that are too short: what was done before the error stays done
    for which in range(5):
        a = matrix(n, n, 3)
        b = matrix(n, n, 4)
        c = zeros(n, n)
        if which == 0: a[9].pop()
        elif which == 1: b[11].pop()
        elif which == 2: c[13].pop()
        elif which == 3: b.pop()
        else: c.pop()
        try:
            ikj(a, b, c, n, n, n)
            print("no error")
        except IndexError as e: print("IndexError", total(c))
    # longer rows than needed are fine
    c = zeros(n + 2, n + 3)
    ikj(matrix(n + 1, n + 4, 3), matrix(n + 5, n + 6, 4), c, n, n, n)
    print("longer", total(c))
    # nan and infinity take part
    a = matrix(n, n, 3)
    a[3][4] = float("inf")
    a[6][1] = float("nan")
    c = zeros(n, n)
    ijk(a, matrix(n, n, 4), c, n, n, n)
    print("inf and nan", c[3][:4], c[6][:3], total([c[2]]))
main()
