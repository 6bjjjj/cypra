# The fast Fourier transform, once by hand with complex numbers in two lists and once with numpy
import numpy as np
import time
from math import cos, sin, pi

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
        wr = [cos(-2 * pi * k / size) for k in range(half)]
        wi = [sin(-2 * pi * k / size) for k in range(half)]
        for start in range(0, n, size):
            for k in range(half):
                a, b = start + k, start + k + half
                xr = re[b] * wr[k] - im[b] * wi[k]
                xi = re[b] * wi[k] + im[b] * wr[k]
                re[b], im[b] = re[a] - xr, im[a] - xi
                re[a], im[a] = re[a] + xr, im[a] + xi
        size *= 2

def main():
    n = 1 << 18
    t = time.time()
    total = 0.0
    for k in range(6):
        re = [float((i * (k + 3)) % 101) / 101.0 for i in range(n)]
        im = [0.0] * n
        fft(re, im)
        total += abs(re[1]) + abs(im[5]) + abs(re[n // 2])
    print("loops", time.time() - t, "check", round(total, 4))
    x = (np.arange(1 << 20) * 7 % 101) / 101.0
    t = time.time()
    total = 0.0
    for k in range(5):
        y = np.fft.fft(x + k)
        total += abs(float(y[1].real)) + abs(float(y[5].imag))
    print("numpy", time.time() - t, "check", round(total, 3))

main()
