# Matrix product, once with three loops and once with @, for Numba on one thread
import numpy as np
from numba import njit
from time import perf_counter

FAST = dict(fastmath=True, error_model="numpy", boundscheck=False)

# The loops i, k, j of the original over arrays, the outer two unrolled by four ("unroll and jam"):
# the same n * n * n multiply-adds, but c is loaded and stored four times less often and a row of b
# serves four rows of c. LLVM does not do this by itself. The plain loops take two and a half times as long.
@njit(**FAST)
def product(a, b):
    n = a.shape[0]
    c = np.zeros((n, n))
    m = n - n % 4
    for i in range(0, m, 4):
        for k in range(0, m, 4):
            p0 = a[i, k];     p1 = a[i, k + 1];     p2 = a[i, k + 2];     p3 = a[i, k + 3]
            q0 = a[i + 1, k]; q1 = a[i + 1, k + 1]; q2 = a[i + 1, k + 2]; q3 = a[i + 1, k + 3]
            r0 = a[i + 2, k]; r1 = a[i + 2, k + 1]; r2 = a[i + 2, k + 2]; r3 = a[i + 2, k + 3]
            s0 = a[i + 3, k]; s1 = a[i + 3, k + 1]; s2 = a[i + 3, k + 2]; s3 = a[i + 3, k + 3]
            for j in range(n):
                b0 = b[k, j]; b1 = b[k + 1, j]; b2 = b[k + 2, j]; b3 = b[k + 3, j]
                c[i, j] += p0 * b0 + p1 * b1 + p2 * b2 + p3 * b3
                c[i + 1, j] += q0 * b0 + q1 * b1 + q2 * b2 + q3 * b3
                c[i + 2, j] += r0 * b0 + r1 * b1 + r2 * b2 + r3 * b3
                c[i + 3, j] += s0 * b0 + s1 * b1 + s2 * b2 + s3 * b3
        # the columns of a that are left over
        for r in range(i, i + 4):
            for k in range(m, n):
                x = a[r, k]
                for j in range(n):
                    c[r, j] += x * b[k, j]
    # the rows that are left over
    for i in range(m, n):
        for k in range(n):
            x = a[i, k]
            for j in range(n):
                c[i, j] += x * b[k, j]
    return c

# Both numpy and Numba hand @ to OpenBLAS (Numba to the one inside SciPy); they are equally quick here
@njit(**FAST)
def library_product(x, y):
    return x @ y

def main():
    n = 500
    i, j = np.indices((n, n))
    a = ((i * j) % 7 + 1) / 3.0
    b = ((i + 2 * j) % 11 + 1) / 5.0
    m = 1000
    x = (np.arange(m * m).reshape(m, m) % 7 + 1) / 3.0
    y = (np.arange(m * m).reshape(m, m) % 11 + 1) / 5.0

    small = np.ones((9, 9))
    t = perf_counter()
    product(small, small)
    library_product(small, small)
    print("compile", perf_counter() - t)

    t = perf_counter()
    c = product(a, b)
    t = perf_counter() - t
    print("loops", t, "check", round(float(c.sum()) / 1e3, 3))

    t = perf_counter()
    z = library_product(x, y)
    t = perf_counter() - t
    print("numpy", t, "check", round(float(z.sum()) / 1e4, 3))

main()
