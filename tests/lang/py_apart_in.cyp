def fill(a: list[float], b: list[float], y: list[float]) -> None:
    for i in range(len(y)):
        t = 1.0 if 9.0 in a else 2.0
        y[i] = 9.0 * t / b[i]

a = [1.0, 9.0, 3.0, 4.0]
fill(a, [2.0] * 4, a)
print(a)
