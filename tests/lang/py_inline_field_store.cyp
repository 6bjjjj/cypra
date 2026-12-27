def put(xs: list[int], i: int, v: int) -> None: xs[i] = v

class Two:
    def __init__(self) -> None:
        self.a = [10, 20, 30]
        self.b = [40, 50, 60]
    def turn(self) -> int:
        self.a = self.b
        return 1
    def go(self) -> None: put(self.a, self.turn(), 7)

t = Two()
old = t.a
t.go()
print(old, t.b)
