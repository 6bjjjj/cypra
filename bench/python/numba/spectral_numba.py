# Spectral norm: the program of bench/python with as few changes as Numba needs: @njit, arrays of NumPy in place of lists of numbers
import time
import numpy as np
from math import sqrt
from numba import njit

@njit
def eval_a(i, j): return 1.0 / ((i + j) * (i + j + 1) // 2 + i + 1)

@njit
def times(u):
    out = np.zeros(len(u))
    for i in range(len(u)):
        s = 0.0
        for j in range(len(u)): s += eval_a(i, j) * u[j]
        out[i] = s
    return out

@njit
def times_turned(u):
    out = np.zeros(len(u))
    for i in range(len(u)):
        s = 0.0
        for j in range(len(u)): s += eval_a(j, i) * u[j]
        out[i] = s
    return out

@njit
def norm(n, rounds):
    u = np.ones(n)
    v = np.zeros(n)
    for _ in range(rounds):
        v = times_turned(times(u))
        u = times_turned(times(v))
    a, b = 0.0, 0.0
    for i in range(n):
        a += u[i] * v[i]
        b += v[i] * v[i]
    return sqrt(a / b)

def main():
    t = time.perf_counter(); norm(4, 1); print("compile", time.perf_counter() - t)
    t = time.perf_counter()
    r = norm(2000, 10)
    print("norm", time.perf_counter() - t, "check", round(r, 9))

main()
