# plain loops
import sys
from math import sqrt

# The element of the infinite matrix in row i and column j
def a(i: int, j: int) -> int: return (i + j) * (i + j + 1) // 2 + i + 1

def times(v: list[float]) -> list[float]:                # A v
    out = []
    for i in range(len(v)):
        s = 0.0
        for j, x in enumerate(v): s += x / a(i, j)
        out.append(s)
    return out

def times_transposed(v: list[float]) -> list[float]:     # A' v
    out = []
    for i in range(len(v)):
        s = 0.0
        for j, x in enumerate(v): s += x / a(j, i)
        out.append(s)
    return out

def main():
    n = int(sys.argv[1])
    u = [1.0] * n
    v = u
    for _ in range(10):
        v = times_transposed(times(u))
        u = times_transposed(times(v))
    uv, vv = 0.0, 0.0
    for x, y in zip(u, v):
        uv += x * y
        vv += y * y
    print(f"{sqrt(uv / vv):.9f}")
main()
