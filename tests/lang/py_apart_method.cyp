class Box:
    def __init__(self, xs: list[float]) -> None: self.xs = xs
    def total(self) -> float:
        s = 0.0
        for x in self.xs: s += x
        return s
    def spread(self, b: list[float], y: list[float]) -> None:
        for i in range(len(y)):
            t = self.total()
            y[i] = t / b[i]

a = [1.0, 2.0, 3.0, 4.0]
Box(a).spread([2.0] * 4, a)
print(a)
