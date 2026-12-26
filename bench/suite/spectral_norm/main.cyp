# Spectral norm of the infinite matrix A(i, j) = 1 / ((i + j) * (i + j + 1) / 2 + i + 1), by the power method.
from math import sqrt

N = 3000


def eval_a(i, j):
    return 1.0 / ((i + j) * (i + j + 1) // 2 + i + 1)


def times(u):
    result = []
    for i in range(len(u)):
        total = 0.0
        for j, uj in enumerate(u):
            total += eval_a(i, j) * uj
        result.append(total)
    return result


def times_transposed(u):
    result = []
    for i in range(len(u)):
        total = 0.0
        for j, uj in enumerate(u):
            total += eval_a(j, i) * uj
        result.append(total)
    return result


def times_ata(u):
    return times_transposed(times(u))


def main():
    u = [1.0] * N
    v = u
    for _ in range(10):
        v = times_ata(u)
        u = times_ata(v)
    vbv = 0.0
    vv = 0.0
    for ui, vi in zip(u, v):
        vbv += ui * vi
        vv += vi * vi
    print(f"{sqrt(vbv / vv):.9f}")


if __name__ == "__main__":
    main()
