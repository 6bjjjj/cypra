# the method of spectral_norm_tuned, on all cores
import sys
from math import sqrt
from spectral_norm_tuned import ROWS, times
PARTS = 8

def product(v: list[float], transposed: bool) -> list[float]:
    n = len(v)
    some = (n + PARTS * ROWS - 1) // (PARTS * ROWS) * ROWS
    parts = parallel [times(v, i, min(i + some, n), transposed) for i in range(0, n, some)]
    return [x for part in parts for x in part]

def main():
    n = int(sys.argv[1])
    u = [1.0] * n
    v = u
    for _ in range(10):
        v = product(product(u, False), True)
        u = product(product(v, False), True)
    uv, vv = 0.0, 0.0
    for x, y in zip(u, v):
        uv += x * y
        vv += y * y
    print(f"{sqrt(uv / vv):.9f}")
