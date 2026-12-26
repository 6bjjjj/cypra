# list[list[float]], loops i, k, j
#
# The order of the loops is that of matmul.jl of the collection: each row of the product adds up rows of b.
import sys
from notify import notify, notify_with_pid

def mat_gen(n: int, seed: float) -> list[list[float]]:
    tmp = seed / n / n
    return [[tmp * (i - j) * (i + j) for j in range(n)] for i in range(n)]

def mat_mul(a: list[list[float]], b: list[list[float]]) -> list[list[float]]:
    c = [[0.0] * len(b[0]) for _ in a]
    for i in range(len(a)):
        for k in range(len(b)):
            for j in range(len(b[0])):
                c[i][j] += a[i][k] * b[k][j]
    return c

def calc(n: int) -> float:
    n = n // 2 * 2
    c = mat_mul(mat_gen(n, 1.0), mat_gen(n, 2.0))
    return c[n // 2][n // 2]

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 100
    left, right = calc(101), -18.67
    assert abs(left - right) <= 0.1

    notify_with_pid("Cypra")
    result = calc(n)
    notify("stop")
    print(result)
