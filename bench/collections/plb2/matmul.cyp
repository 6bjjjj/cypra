# list[list[float]], loops i, k, j
import sys

def mat_gen(n: int) -> list[list[float]]:
    tmp = 1.0 / n / n
    return [[tmp * (i - j) * (i + j) for j in range(n)] for i in range(n)]

def mat_mul(a: list[list[float]], b: list[list[float]]) -> list[list[float]]:
    n, p, m = len(a), len(b), len(b[0])
    c = [[0.0] * m for _ in range(n)]
    for i in range(n):
        for k in range(p):
            for j in range(m):
                c[i][j] += a[i][k] * b[k][j]
    return c

def main():
    n = int(sys.argv[1]) if len(sys.argv) > 1 else 1500
    c = mat_mul(mat_gen(n), mat_gen(n))
    print(f"{c[n // 2][n // 2]:f}")
