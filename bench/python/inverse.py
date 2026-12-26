# The inverse of a matrix, once by hand (Gauss and Jordan, lists) and once with numpy
import numpy as np
import time

def inverse(a, n):
    m = [a[i][:] + [1.0 if i == j else 0.0 for j in range(n)] for i in range(n)]
    for c in range(n):
        p = c
        for r in range(c + 1, n):
            if abs(m[r][c]) > abs(m[p][c]): p = r
        m[c], m[p] = m[p], m[c]
        top = m[c]
        d = top[c]
        for j in range(2 * n): top[j] /= d
        for r in range(n):
            if r != c:
                row = m[r]
                f = row[c]
                if f != 0.0:
                    for j in range(2 * n): row[j] -= f * top[j]
    return [r[n:] for r in m]

def main():
    n = 300
    a = [[float((i * 7 + j * 13) % 17) / 17.0 + (float(n) if i == j else 0.0) for j in range(n)] for i in range(n)]
    t = time.time()
    b = inverse(a, n)
    print("loops", time.time() - t, "check", round(sum([b[i][i] for i in range(n)]), 9))
    k = 600
    i = np.arange(k * k).reshape(k, k)
    x = (i % 17) / 17.0 + np.eye(k) * k
    t = time.time()
    y = np.linalg.inv(x)
    print("numpy", time.time() - t, "check", round(float(np.trace(y)), 9))

main()
