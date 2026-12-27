def at(xs: list[int], i: int) -> int: return xs[i] + 1

class Two:
    def __init__(self) -> None:
        self.a = [10, 20, 30]
        self.b = [40, 50, 60]
    def turn(self) -> int:
        self.a, self.b = self.b, self.a
        return 1
    def go(self) -> int: return at(self.a, self.turn())

print(Two().go())
