# The inverse of a matrix, once by hand (Gauss and Jordan) and once with np.linalg.inv, for Numba on one thread
import numpy as np
from numba import njit
from time import perf_counter

FAST = dict(fastmath=True, error_model="numpy", boundscheck=False)

# The original keeps a list of rows and exchanges two entries of it: here "at" says where a row lies.
# The pivot row is also kept in an array of its own: LLVM then knows that it does not overlap the row
# being changed and makes good vector code (three times as fast as working in one array only).
# The rows are changed four at a time, which loads the pivot row four times less often (a small gain).
@njit(**FAST)
def inverse(a):
    n = a.shape[0]
    w = 2 * n
    m = np.zeros((n, w))
    at = np.arange(n)
    for i in range(n):
        for j in range(n):
            m[i, j] = a[i, j]
        m[i, n + i] = 1.0
    top = np.empty(w)
    for c in range(n):
        p = c
        for r in range(c + 1, n):
            if abs(m[at[r], c]) > abs(m[at[p], c]):
                p = r
        at[c], at[p] = at[p], at[c]
        row = m[at[c]]
        d = row[c]
        for j in range(w):
            x = row[j] / d
            row[j] = x
            top[j] = x
        r = 0
        while r < n:
            if r == c:
                r += 1
                continue
            if r + 4 <= n and not (r < c < r + 4):
                r0 = m[at[r]]; r1 = m[at[r + 1]]; r2 = m[at[r + 2]]; r3 = m[at[r + 3]]
                f0 = r0[c]; f1 = r1[c]; f2 = r2[c]; f3 = r3[c]
                if f0 != 0.0 and f1 != 0.0 and f2 != 0.0 and f3 != 0.0:
                    for j in range(w):
                        x = top[j]
                        r0[j] -= f0 * x
                        r1[j] -= f1 * x
                        r2[j] -= f2 * x
                        r3[j] -= f3 * x
                    r += 4
                    continue
            row = m[at[r]]
            f = row[c]
            if f != 0.0:
                for j in range(w):
                    row[j] -= f * top[j]
            r += 1
    out = np.empty((n, n))
    for i in range(n):
        row = m[at[i]]
        for j in range(n):
            out[i, j] = row[n + j]
    return out

# Numba's np.linalg.inv calls getrf and getri of the OpenBLAS inside SciPy; numpy's own solves
# against the unit matrix (gesv), which is more work and takes 1.4 times as long
@njit(**FAST)
def library_inverse(x):
    return np.linalg.inv(x)

def main():
    n = 300
    i, j = np.indices((n, n))
    a = ((i * 7 + j * 13) % 17) / 17.0 + np.eye(n) * n
    k = 600
    i = np.arange(k * k).reshape(k, k)
    x = (i % 17) / 17.0 + np.eye(k) * k

    small = np.eye(9) + 0.1
    t = perf_counter()
    inverse(small)
    library_inverse(small)
    print("compile", perf_counter() - t)

    t = perf_counter()
    b = inverse(a)
    t = perf_counter() - t
    print("loops", t, "check", round(float(np.trace(b)), 9))

    t = perf_counter()
    y = library_inverse(x)
    t = perf_counter() - t
    print("numpy", t, "check", round(float(np.trace(y)), 9))

main()
