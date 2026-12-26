# Operations between arrays of different shapes, written for Numba.
# Loops instead of array expressions: no temporary array is made, and the whole expression is one pass.
# NumPy needs about 400 and 190 ms for the two parts, the array expressions compiled by Numba 110 and 190 ms.
import math
import time

import numpy as np
from numba import njit

# fastmath lets the sums run in SIMD registers; the check values stay equal
fast = njit(fastmath=True, error_model="numpy", boundscheck=False)

@fast
def rows(a, row, column, steps):
    n, m = a.shape
    inverse = np.empty(m)
    total = 0.0
    for k in range(steps):
        # one division per column and step, then products: more than twice as fast as dividing every element
        for j in range(m):
            inverse[j] = 1.0 / (1.0 + row[j])
        for i in range(n):
            c = column[i]
            s = 0.0
            for j in range(m):
                s += ((a[i, j] - row[j]) * c + k) * inverse[j] - c
            total += s
    return total

@fast
def pairs(p, q, steps):
    # p and q hold x, y and z as three rows: 8 pairs fit in one register.
    # With x, y, z side by side, as in the original, this loop is three times slower.
    qx, qy, qz = q[0], q[1], q[2]
    total = 0.0
    for k in range(steps):
        f = 1.0 + k
        for i in range(p.shape[1]):
            x, y, z = p[0, i], p[1, i], p[2, i]
            s = 0.0
            for j in range(q.shape[1]):
                dx = x - qx[j] * f
                dy = y - qy[j] * f
                dz = z - qz[j] * f
                s += math.sqrt(dx * dx + dy * dy + dz * dz)
            total += s
    return total

def aligned(a):
    # A copy that begins at a cache line, made before the clock starts. NumPy gives arrays that begin
    # there or 16 bytes behind it, and then every SIMD load touches two lines (up to 15 percent slower).
    room = np.empty(a.nbytes + 64, np.uint8)
    skip = -room.ctypes.data % 64
    b = room[skip:skip + a.nbytes].view(a.dtype).reshape(a.shape)
    b[...] = a
    return b

def main():
    t = time.perf_counter()
    rows(np.ones((4, 4)), np.ones(4), np.ones(4), 1)
    pairs(np.ones((3, 4)), np.ones((3, 4)), 1)
    compile_time = time.perf_counter() - t

    n, m = 1500, 1200
    a = aligned((np.arange(n * m).reshape(n, m) % 97) / 97.0)
    row = aligned(np.arange(m) / m)
    column = aligned(np.arange(n) / n)
    # perf_counter: time.time() moves in steps of about 15 ms on Windows with Python 3.12
    t = time.perf_counter()
    total = rows(a, row, column, 30)
    print("rows", time.perf_counter() - t, "check", round(total / 1e6, 6))

    p = aligned(((np.arange(600 * 3).reshape(600, 3) % 53) / 53.0).T)
    q = aligned(((np.arange(600 * 3).reshape(600, 3) % 41) / 41.0).T)
    t = time.perf_counter()
    total = pairs(p, q, 20)
    print("pairs", time.perf_counter() - t, "check", round(total / 1e6, 6))
    print("compile", compile_time)

main()
