def turned(x: list[float], y: list[float], n: int) -> int:
    done = 0
    for i in range(n):
        for j in range(n): x[i + j * n] = y[i * n + j]
        else: done += 1
    return done

n = 16
print(turned([0.0] * 256, [1.0] * 256, n))
