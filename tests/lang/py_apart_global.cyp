G = [1.0, 2.0, 3.0, 4.0]
def total() -> float:
    s = 0.0
    for x in G: s += x
    return s

def fill(b: list[float], y: list[float]) -> None:
    for i in range(len(y)):
        t = total()
        y[i] = t / b[i]

fill([2.0] * 4, G)
print(G)
