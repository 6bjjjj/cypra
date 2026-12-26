# The inverse of a matrix: the program of bench/python with as few changes as Numba needs: @njit, one array of NumPy in place of the list of rows
import time
import numpy as np
from numba import njit

@njit
def inverse(a, n):
    m = np.zeros((n, 2 * n))
    for i in range(n):
        for j in range(n): m[i, j] = a[i, j]
        m[i, n + i] = 1.0
    for c in range(n):
        p = c
        for r in range(c + 1, n):
            if abs(m[r, c]) > abs(m[p, c]): p = r
        if p != c:
            for j in range(2 * n): m[c, j], m[p, j] = m[p, j], m[c, j]
        d = m[c, c]
        for j in range(2 * n): m[c, j] /= d
        for r in range(n):
            if r != c:
                f = m[r, c]
                if f != 0.0:
                    for j in range(2 * n): m[r, j] -= f * m[c, j]
    return m[:, n:].copy()

@njit
def library(x): return np.linalg.inv(x)

def main():
    t = time.perf_counter(); inverse(np.eye(3), 3); library(np.eye(3)); print("compile", time.perf_counter() - t)
    n = 300
    a = np.array([[float((i * 7 + j * 13) % 17) / 17.0 + (float(n) if i == j else 0.0) for j in range(n)] for i in range(n)])
    t = time.perf_counter()
    b = inverse(a, n)
    print("loops", time.perf_counter() - t, "check", round(sum([float(b[i][i]) for i in range(n)]), 9))
    k = 600
    i = np.arange(k * k).reshape(k, k)
    x = (i % 17) / 17.0 + np.eye(k) * k
    t = time.perf_counter()
    y = library(x)
    print("numpy", time.perf_counter() - t, "check", round(float(np.trace(y)), 9))

main()
