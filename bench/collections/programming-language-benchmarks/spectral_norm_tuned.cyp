# eight rows, four columns to a division
import sys
from math import sqrt
ROWS = 8

# Rows first .. end - 1 of A v, or of A' v when transposed. Eight rows at once: the C compiler puts each step of `for k in range(ROWS)` into vectors.
# Along a row the elements of A grow by i + j (A' by i + j + 1) from column j - 1 to j, so they are made by additions, without a rounding error. And
# four fractions are added over a common denominator, because dividing is what takes the time. All elements of A are at
# least 1: max(.., 1.0) says so to the C compiler, which can then leave out the test for a division by zero and use vectors for the division, too.
def times(v: list[float], first: int, end: int, transposed: bool) -> list[float]:
    n = len(v)
    out: list[float] = []
    out.reserve(end - first + ROWS)
    for i in range(first, end, ROWS):
        a = [0.0] * ROWS                 # the element in the last column done
        d0 = [0.0] * ROWS                # what the next four columns add to it
        d1 = [0.0] * ROWS
        d2 = [0.0] * ROWS
        d3 = [0.0] * ROWS
        s = [0.0] * ROWS
        for k in range(ROWS):
            r = float(i + k)
            a[k] = r * (r + 1) * 0.5 + 1 + (0.0 if transposed else r)
            step = r + (2.0 if transposed else 1.0)
            d0[k], d1[k], d2[k], d3[k] = step, 2 * step + 1, 3 * step + 3, 4 * step + 6
            s[k] = v[0] / a[k]
        j = 1
        while j + 4 <= n:
            v0, v1, v2, v3 = v[j], v[j + 1], v[j + 2], v[j + 3]
            for k in range(ROWS):
                a0, a1, a2, a3 = a[k] + d0[k], a[k] + d1[k], a[k] + d2[k], a[k] + d3[k]
                a[k] = a3
                d0[k] += 4
                d1[k] += 8
                d2[k] += 12
                d3[k] += 16
                a01 = a0 * a1
                a012 = a01 * a2
                s[k] += (((v0 * a1 + v1 * a0) * a2 + v2 * a01) * a3 + v3 * a012) / max(a012 * a3, 1.0)
            j += 4
        while j < n:
            for k in range(ROWS):
                a[k] += d0[k]
                d0[k] += 1
                s[k] += v[j] / a[k]
            j += 1
        out += s
    del out[end - first:]
    return out

def main():
    n = int(sys.argv[1])
    u = [1.0] * n
    v = u
    for _ in range(10):
        v = times(times(u, 0, n, False), 0, n, True)
        u = times(times(v, 0, n, False), 0, n, True)
    uv, vv = 0.0, 0.0
    for x, y in zip(u, v):
        uv += x * y
        vv += y * y
    print(f"{sqrt(uv / vv):.9f}")
