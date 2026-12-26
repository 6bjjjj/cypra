# Operations between arrays of different shapes: the program of bench/python with as few changes as Numba needs: @njit on the same expressions
import time
import numpy as np
from numba import njit

@njit
def rows(a, row, column, steps):
    total = 0.0
    for k in range(steps):
        b = (a - row) * column + k
        c = b / (1.0 + row) - column
        total += c.sum()
    return total

@njit
def pairs(p, q, steps):
    total = 0.0
    for k in range(steps):
        d = p - q * (1.0 + k)
        total += np.sqrt((d * d).sum(axis=2)).sum()
    return total

def main():
    n, m = 1500, 1200
    a = (np.arange(n * m).reshape(n, m) % 97) / 97.0
    row = np.arange(m) / m
    column = (np.arange(n) / n).reshape(n, 1)
    p = (np.arange(600 * 3).reshape(600, 1, 3) % 53) / 53.0
    q = (np.arange(600 * 3).reshape(1, 600, 3) % 41) / 41.0
    t = time.perf_counter(); rows(a, row, column, 1); pairs(p, q, 1); print("compile", time.perf_counter() - t)
    t = time.perf_counter()
    total = rows(a, row, column, 30)
    print("rows", time.perf_counter() - t, "check", round(float(total) / 1e6, 6))
    t = time.perf_counter()
    total = pairs(p, q, 20)
    print("pairs", time.perf_counter() - t, "check", round(float(total) / 1e6, 6))

main()
