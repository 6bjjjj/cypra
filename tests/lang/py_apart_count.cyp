def fill(a: list[float], b: list[float], y: list[float]) -> None:
    for i in range(len(y)):
        t = a.count(1.0)
        y[i] = t / b[i]

a = [1.0, 1.0, 1.0, 1.0]
fill(a, [2.0] * 4, a)
print(a)
