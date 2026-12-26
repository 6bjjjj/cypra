# The fast Fourier transform: the program of bench/python with as few changes as Numba needs: @njit, arrays of NumPy in place of lists of numbers. Numba does not know np.fft: that part is NumPy itself
import time
import numpy as np
from math import cos, sin, pi
from numba import njit

@njit
def fft(re, im):
    n = len(re)
    j = 0
    for i in range(1, n):
        bit = n >> 1
        while j & bit:
            j ^= bit
            bit >>= 1
        j |= bit
        if i < j:
            re[i], re[j] = re[j], re[i]
            im[i], im[j] = im[j], im[i]
    size = 2
    while size <= n:
        half = size // 2
        wr = np.array([cos(-2 * pi * k / size) for k in range(half)])
        wi = np.array([sin(-2 * pi * k / size) for k in range(half)])
        for start in range(0, n, size):
            for k in range(half):
                a, b = start + k, start + k + half
                xr = re[b] * wr[k] - im[b] * wi[k]
                xi = re[b] * wi[k] + im[b] * wr[k]
                re[b], im[b] = re[a] - xr, im[a] - xi
                re[a], im[a] = re[a] + xr, im[a] + xi
        size *= 2

@njit
def loops(n, rounds):
    total = 0.0
    for k in range(rounds):
        re = np.array([float((i * (k + 3)) % 101) / 101.0 for i in range(n)])
        im = np.zeros(n)
        fft(re, im)
        total += abs(re[1]) + abs(im[5]) + abs(re[n // 2])
    return total

def main():
    t = time.perf_counter(); loops(16, 1); print("compile", time.perf_counter() - t)
    t = time.perf_counter()
    total = loops(1 << 18, 6)
    print("loops", time.perf_counter() - t, "check", round(total, 4))
    x = (np.arange(1 << 20) * 7 % 101) / 101.0
    t = time.perf_counter()
    total = 0.0
    for k in range(5):
        y = np.fft.fft(x + k)
        total += abs(float(y[1].real)) + abs(float(y[5].imag))
    print("numpy", time.perf_counter() - t, "check", round(total, 3))

main()
