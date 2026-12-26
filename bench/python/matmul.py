# Matrix product, once with three loops over lists and once with numpy's @
import numpy as np
import time

def product(a, b, n):
    c = [[0.0] * n for _ in range(n)]
    for i in range(n):
        row, out = a[i], c[i]
        for k in range(n):
            x, other = row[k], b[k]
            for j in range(n):
                out[j] += x * other[j]
    return c

def main():
    n = 500
    a = [[float((i * j) % 7 + 1) / 3.0 for j in range(n)] for i in range(n)]
    b = [[float((i + 2 * j) % 11 + 1) / 5.0 for j in range(n)] for i in range(n)]
    t = time.time()
    c = product(a, b, n)
    print("loops", time.time() - t, "check", round(sum([sum(r) for r in c]) / 1e3, 3))
    m = 1000
    x = (np.arange(m * m).reshape(m, m) % 7 + 1) / 3.0
    y = (np.arange(m * m).reshape(m, m) % 11 + 1) / 5.0
    t = time.time()
    z = x @ y
    print("numpy", time.time() - t, "check", round(float(z.sum()) / 1e4, 3))

main()
