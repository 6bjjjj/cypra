def product(x: list[float], a: list[float], y: list[float], n: int) -> str:
    for i in range(n):
        for k in range(n):
            for j in range(n): x[i * n + j] += a[i * n + k] * y[k * n + j]
    else:
        return "all rounds"
    return "not reached"

n = 17
print(product([0.0] * 289, [1.0] * 289, [1.0] * 289, n))
