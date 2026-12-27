def fill(a: list[float], c: list[float], b: list[float], y: list[float]) -> None:
    for i in range(len(y)):
        t = 1.0 if a < c else 2.0
        y[i] = t / b[i]

a = [1.0, 1.0, 1.0, 1.0]
fill(a, [0.6, 1.0, 9.0], [4.0] * 4, a)
print(a)
