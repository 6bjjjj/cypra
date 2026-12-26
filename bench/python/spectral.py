# Spectral norm of an infinite matrix (the program of the benchmarks game)
import time
from math import sqrt

def eval_a(i, j): return 1.0 / ((i + j) * (i + j + 1) // 2 + i + 1)

def times(u):
    out = []
    for i in range(len(u)):
        s = 0.0
        for j in range(len(u)): s += eval_a(i, j) * u[j]
        out.append(s)
    return out

def times_turned(u):
    out = []
    for i in range(len(u)):
        s = 0.0
        for j in range(len(u)): s += eval_a(j, i) * u[j]
        out.append(s)
    return out

def main():
    n = 2000
    u = [1.0] * n
    v = [0.0] * n
    t = time.time()
    for _ in range(10):
        v = times_turned(times(u))
        u = times_turned(times(v))
    a, b = 0.0, 0.0
    for i in range(n):
        a += u[i] * v[i]
        b += v[i] * v[i]
    print("norm", time.time() - t, "check", round(sqrt(a / b), 9))

main()
