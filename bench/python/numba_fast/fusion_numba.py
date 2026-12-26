# One expression of many operations on whole arrays, written for Numba.
# One loop over the elements: every array is read once per step and nothing is stored.
# NumPy needs about 750 and 330 ms for the two parts, the same expressions compiled by Numba 140 and 80 ms
# (Numba makes one loop of each expression too, but still writes the result array and reads it again for the sum).
import math
import time

import numpy as np
from numba import njit

# fastmath lets the sum run in SIMD registers; the check values stay equal
fast = njit(fastmath=True, error_model="numpy", boundscheck=False)

@fast
def polynomial(x, y, z, steps):
    # indices and not zip(x, y, z): Numba does not make SIMD code of zip, which is 25 times slower
    total = 0.0
    for k in range(steps):
        s = 0.0
        for i in range(x.size):
            s += (3.0 * x[i] * x[i] + 2.0 * y[i] * z[i] - (x[i] + y[i]) * 0.5
                  + (z[i] - 0.25) * (z[i] - 0.25) + k)
        total += s
    return total

@fast
def root(x, y, z, steps):
    total = 0.0
    for k in range(steps):
        s = 0.0
        for i in range(x.size):
            s += math.sqrt(x[i] * x[i] + y[i] * y[i] + z[i] * z[i]) / (1.0 + abs(x[i] - y[i]) * k)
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
    small = np.ones(4)
    polynomial(small, small, small, 1)
    root(small, small, small, 1)
    compile_time = time.perf_counter() - t

    n = 1000000
    x = aligned(np.arange(n) / n)
    y = aligned(np.arange(n) % 1000 / 1000.0)
    z = aligned(1.0 - x)
    # perf_counter: time.time() moves in steps of about 15 ms on Windows with Python 3.12
    t = time.perf_counter()
    total = polynomial(x, y, z, 40)
    print("polynomial", time.perf_counter() - t, "check", round(total / 1e6, 6))
    t = time.perf_counter()
    total = root(x, y, z, 20)
    print("root", time.perf_counter() - t, "check", round(total / 1e6, 6))
    print("compile", compile_time)

main()
