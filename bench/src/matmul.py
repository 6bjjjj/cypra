def matmul(a: list[list[float]], b: list[list[float]], n: int) -> list[list[float]]:
    c = [[0.0] * n for _ in range(n)]
    for i in range(n):
        for k in range(n):
            x = a[i][k]
            for j in range(n):
                c[i][j] += x * b[k][j]
    return c
def main():
    n = 700
    a = [[float(i * j % 7) for j in range(n)] for i in range(n)]
    b = [[float(i + j) for j in range(n)] for i in range(n)]
    c = matmul(a, b, n)
    print(sum(c[i][i] for i in range(n)))

main()
