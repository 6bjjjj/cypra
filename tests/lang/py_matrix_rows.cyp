# A matrix times a vector, stored into a list that may be one of the rows, or the vector: rows in the matrix itself, rows with a name of their own, rows that others share
def times(a: list[list[float]], x: list[float], y: list[float], n: int):
    for i in range(n):
        s = 0.0
        for k in range(n): s += a[i][k] * x[k]
        y[i] = s
def counts(a: list[list[int]], x: list[int], y: list[int], n: int):
    for i in range(n):
        s = 0
        for k in range(n): s += a[i][k] * x[k]
        y[i] = s % 1000

def matrix(n: int) -> list[list[float]]: return [[float((i * 7 + k * 3) % 11) for k in range(n)] for i in range(n)]
for n in [1, 2, 3, 4, 5, 7, 8, 9, 16, 33, 300]:
    a = matrix(n)
    y = [0.0] * n
    times(a, a[0], y, n)
    first = sum(y)
    times(a, a[n // 2], a[n - 1], n)            # the last row is the result
    times(a, a[n - 1], a[0], n)
    times(a, y, y, n)
    row = a[n // 3]
    times(a, y, row, n)
    b = a[1:] + a[:1]                           # the same rows in another matrix
    times(b, y, a[n // 2], n)
    c = [[(i * k + 1) % 13 for k in range(n)] for i in range(n)]
    d = [c[0]] * n                              # one row again and again
    counts(c, c[0], c[n - 1], n)
    counts(d, c[n // 2], c[0], n)
    counts(d, d[0], d[n - 1], n)
    print(n, first, sum(y), [round(sum(r) % 1000, 3) for r in a][:9], [sum(r) for r in c][:9], sum(d[0]))
