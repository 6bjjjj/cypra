def total(a: list[float]) -> float:
    s = 0.0
    for x in a: s += x
    return s

def fill(a: list[float], b: list[float], y: list[float]) -> None:
    for i in range(len(y)):
        t = total(a)
        y[i] = t / b[i]

a = [1.0, 2.0, 3.0, 4.0]
fill(a, [2.0] * 4, a)
print(a)
