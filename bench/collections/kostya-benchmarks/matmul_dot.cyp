# transposed b, dot products as in C and Rust
import sys
from notify import notify, notify_with_pid

def mat_gen(n: int, seed: float) -> list[list[float]]:
    tmp = seed / n / n
    return [[tmp * (i - j) * (i + j) for j in range(n)] for i in range(n)]

def mat_mul(a: list[list[float]], b: list[list[float]]) -> list[list[float]]:
    columns = [[row[j] for row in b] for j in range(len(b[0]))]
    c: list[list[float]] = []
    for row in a:
        out: list[float] = []
        for column in columns:
            total = 0.0
            for k in range(len(row)): total += row[k] * column[k]
            out.append(total)
        c.append(out)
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
