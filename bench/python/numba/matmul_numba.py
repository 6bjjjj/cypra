# Matrix product: the program of bench/python with as few changes as Numba needs: @njit, arrays of NumPy in place of lists of numbers
import time
import numpy as np
from numba import njit

@njit
def product(a, b, n):
    c = np.zeros((n, n))
    for i in range(n):
        for k in range(n):
            x = a[i, k]
            for j in range(n):
                c[i, j] += x * b[k, j]
    return c

@njit
def at(x, y): return x @ y

def main():
    t = time.perf_counter(); product(np.ones((4, 4)), np.ones((4, 4)), 4); at(np.ones((4, 4)), np.ones((4, 4))); print("compile", time.perf_counter() - t)
    n = 500
    a = np.array([[float((i * j) % 7 + 1) / 3.0 for j in range(n)] for i in range(n)])
    b = np.array([[float((i + 2 * j) % 11 + 1) / 5.0 for j in range(n)] for i in range(n)])
    t = time.perf_counter()
    c = product(a, b, n)
    print("loops", time.perf_counter() - t, "check", round(float(c.sum()) / 1e3, 3))
    m = 1000
    x = (np.arange(m * m).reshape(m, m) % 7 + 1) / 3.0
    y = (np.arange(m * m).reshape(m, m) % 11 + 1) / 5.0
    t = time.perf_counter()
    z = at(x, y)
    print("numpy", time.perf_counter() - t, "check", round(float(z.sum()) / 1e4, 3))

main()
