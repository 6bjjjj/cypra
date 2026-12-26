# The fast Fourier transform, once by hand and once with numpy, for Numba on one thread
import numpy as np
from math import pi
from numba import njit
from time import perf_counter

FAST = dict(fastmath=True, error_model="numpy", boundscheck=False)

# Real and imaginary parts stay in two arrays, as in the original: the butterflies then become plain
# vector code. With one complex array the reversal is quicker, but every butterfly has to shuffle.

# Bit reversal of one array. Two passes, one for each array, disturb the cache less than one for both.
@njit(**FAST)
def reverse(x):
    n = len(x)
    j = 0
    for i in range(1, n):
        bit = n >> 1
        while j & bit:
            j ^= bit
            bit >>= 1
        j |= bit
        if i < j:
            x[i], x[j] = x[j], x[i]

# cos and sin of -2 pi k / size for every k below half. Numba has vector versions of cos and sin only
# with Intel's SVML, which is not installed here, and math.cos and math.sin go one number at a time
# (the whole part would take 13 ms longer). These are the usual polynomials (fdlibm) on -pi/4 .. pi/4 after
# taking off whole quarter turns; LLVM makes vectors of them. They differ from math.cos by 4e-16 at most.
@njit(**FAST)
def turns(wr, wi):
    half = len(wr)
    step = -2.0 / half
    for k in range(half):
        x = step * k
        q = np.floor(x + 0.5)
        r = (x - q) * (pi / 2)
        z = r * r
        s = r + r * z * (-1.66666666666666307295e-1 + z * (8.33333333332211858878e-3 + z * (
            -1.98412698295895385996e-4 + z * (2.75573136213857245213e-6 + z * (
            -2.50507477628578072866e-8 + z * 1.58962301576546568060e-10)))))
        c = 1.0 - 0.5 * z + z * z * (4.16666666666665929218e-2 + z * (-1.38888888888730564116e-3 + z * (
            2.48015872888517045348e-5 + z * (-2.75573141792967388112e-7 + z * (
            2.08757008419747316778e-9 + z * -1.13585365213876817300e-11)))))
        # q is 0, -1 or -2 quarter turns
        wr[k] = s if q == -1.0 else (c if q == 0.0 else -c)
        wi[k] = -c if q == -1.0 else (s if q == 0.0 else -s)

# All butterflies of one stage; the four slices tell LLVM what cannot overlap
@njit(**FAST)
def stage(re, im, wr, wi):
    n = len(re)
    half = len(wr)
    size = 2 * half
    for start in range(0, n, size):
        ar = re[start:start + half]
        ai = im[start:start + half]
        br = re[start + half:start + size]
        bi = im[start + half:start + size]
        for k in range(half):
            xr = br[k] * wr[k] - bi[k] * wi[k]
            xi = br[k] * wi[k] + bi[k] * wr[k]
            br[k] = ar[k] - xr
            bi[k] = ai[k] - xi
            ar[k] = ar[k] + xr
            ai[k] = ai[k] + xi

# The same for the first stages, where "half" is shorter than a vector: inlined with a constant "half",
# the inner loop is unrolled and the outer one runs in vectors
@njit(inline="always", **FAST)
def short_stage(re, im, wr, wi, half):
    m = len(re) // (2 * half)
    r = re.reshape(m, 2, half)
    i = im.reshape(m, 2, half)
    for q in range(m):
        for k in range(half):
            xr = r[q, 1, k] * wr[k] - i[q, 1, k] * wi[k]
            xi = r[q, 1, k] * wi[k] + i[q, 1, k] * wr[k]
            ar = r[q, 0, k]
            ai = i[q, 0, k]
            r[q, 0, k] = ar + xr
            i[q, 0, k] = ai + xi
            r[q, 1, k] = ar - xr
            i[q, 1, k] = ai - xi

@njit(**FAST)
def stage_1(re, im, wr, wi): short_stage(re, im, wr, wi, 1)

@njit(**FAST)
def stage_2(re, im, wr, wi): short_stage(re, im, wr, wi, 2)

@njit(**FAST)
def stage_4(re, im, wr, wi): short_stage(re, im, wr, wi, 4)

@njit(**FAST)
def stage_8(re, im, wr, wi): short_stage(re, im, wr, wi, 8)

@njit(**FAST)
def fft(re, im):
    n = len(re)
    reverse(re)
    reverse(im)
    size = 2
    while size <= n:
        half = size // 2
        wr = np.empty(half)
        wi = np.empty(half)
        turns(wr, wi)
        if half == 1:
            stage_1(re, im, wr, wi)
        elif half == 2:
            stage_2(re, im, wr, wi)
        elif half == 4:
            stage_4(re, im, wr, wi)
        elif half == 8:
            stage_8(re, im, wr, wi)
        else:
            stage(re, im, wr, wi)
        size *= 2

# Each round makes its two arrays anew, as the original does
@njit(**FAST)
def loops(n):
    total = 0.0
    for k in range(6):
        re = np.empty(n)
        im = np.zeros(n)
        for i in range(n):
            re[i] = float((i * (k + 3)) % 101) / 101.0
        fft(re, im)
        total += abs(re[1]) + abs(im[5]) + abs(re[n // 2])
    return total

# x + k without a new array for each round
@njit(**FAST)
def add(x, k, out):
    for i in range(len(x)):
        out[i] = x[i] + k

# The upper half of the spectrum of real numbers mirrors the lower half
@njit(**FAST)
def mirror(y):
    n = len(y)
    for i in range(1, n // 2):
        y[n - i] = y[i].conjugate()

# Numba cannot compile np.fft, so the transform itself stays with numpy. The input is real: np.fft.rfft
# makes the lower half and Numba writes the mirrored half, which gives all of np.fft.fft(x + k) in half
# the time that np.fft.fft needs (it turns real numbers into complex ones first).
def library(x):
    n = len(x)
    shifted = np.empty(n)
    total = 0.0
    for k in range(5):
        add(x, k, shifted)
        y = np.empty(n, np.complex128)
        np.fft.rfft(shifted, out=y[:n // 2 + 1])
        mirror(y)
        total += abs(float(y[1].real)) + abs(float(y[5].imag))
    return total

def main():
    n = 1 << 18
    x = (np.arange(1 << 20) * 7 % 101) / 101.0

    t = perf_counter()
    loops(64)
    library(x[:64].copy())
    print("compile", perf_counter() - t)

    t = perf_counter()
    total = loops(n)
    t = perf_counter() - t
    print("loops", t, "check", round(total, 4))

    t = perf_counter()
    total = library(x)
    t = perf_counter() - t
    print("numpy", t, "check", round(total, 3))

main()
