class Two:
    def __init__(self) -> None:
        self.a = [10, 20, 30]
        self.b = [40, 50, 60]
    def turn(self) -> int:
        self.a, self.b = self.b, self.a
        return 1
    def go(self) -> int: return late(self.a, self)

def late(xs: list[int], t: Two) -> int:
    k = t.turn()
    return xs[k]

print(Two().go())
