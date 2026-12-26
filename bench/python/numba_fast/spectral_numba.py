# Spectral norm of an infinite matrix (the program of the benchmarks game), for Numba on one thread
import numpy as np
from math import sqrt
from numba import njit
from time import perf_counter

FAST = dict(fastmath=True, error_model="numpy", boundscheck=False)

# The indices as floats: (i + j) * (i + j + 1) is even and far below 2 ** 53, so half of it is exact, and
# the loop needs no change from integers to floats. What is left is one division for each entry; every
# form that was tried ends at the speed of the divider.
@njit(inline="always", **FAST)
def eval_a(i, j):
    return 1.0 / ((i + j) * (i + j + 1.0) * 0.5 + i + 1.0)

# fastmath lets LLVM add up the sum in vectors
@njit(**FAST)
def times(u):
    n = len(u)
    out = np.empty(n)
    for i in range(n):
        s = 0.0
        for j in range(n):
            s += eval_a(float(i), float(j)) * u[j]
        out[i] = s
    return out

@njit(**FAST)
def times_turned(u):
    n = len(u)
    out = np.empty(n)
    for i in range(n):
        s = 0.0
        for j in range(n):
            s += eval_a(float(j), float(i)) * u[j]
        out[i] = s
    return out

@njit(**FAST)
def norm(u, v):
    for _ in range(10):
        v = times_turned(times(u))
        u = times_turned(times(v))
    a = 0.0
    b = 0.0
    for i in range(len(u)):
        a += u[i] * v[i]
        b += v[i] * v[i]
    return a, b

def main():
    n = 2000
    u = np.ones(n)
    v = np.zeros(n)

    t = perf_counter()
    norm(np.ones(16), np.zeros(16))
    print("compile", perf_counter() - t)

    t = perf_counter()
    a, b = norm(u, v)
    t = perf_counter() - t
    print("norm", t, "check", round(sqrt(a / b), 9))

main()
