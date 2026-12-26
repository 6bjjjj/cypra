# One expression of many operations on whole arrays: the program of bench/python with as few changes as Numba needs: @njit on the same expressions
import time
import numpy as np
from numba import njit

@njit
def polynomial(x, y, z, steps):
    total = 0.0
    for k in range(steps):
        r = 3.0 * x * x + 2.0 * y * z - (x + y) * 0.5 + (z - 0.25) * (z - 0.25) + k
        total += r.sum()
    return total

@njit
def root(x, y, z, steps):
    total = 0.0
    for k in range(steps):
        r = np.sqrt(x * x + y * y + z * z) / (1.0 + np.abs(x - y) * k)
        total += r.sum()
    return total

def main():
    n = 1000000
    x = np.arange(n) / n
    y = np.arange(n) % 1000 / 1000.0
    z = 1.0 - x
    t = time.perf_counter(); polynomial(x, y, z, 1); root(x, y, z, 1); print("compile", time.perf_counter() - t)
    t = time.perf_counter()
    total = polynomial(x, y, z, 40)
    print("polynomial", time.perf_counter() - t, "check", round(float(total) / 1e6, 6))
    t = time.perf_counter()
    total = root(x, y, z, 20)
    print("root", time.perf_counter() - t, "check", round(float(total) / 1e6, 6))

main()
