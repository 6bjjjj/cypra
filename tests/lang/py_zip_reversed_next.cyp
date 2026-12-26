# reversed(field) beside an object with __next__ that gives the field another list
class Curve:
    def __init__(self) -> None:
        self.ys = [k / 4 for k in range(6000)]
    def bend(self, k: int) -> None:
        self.ys = [k + j / 8 for j in range(5000)]

class Hand:
    def __init__(self, c: Curve) -> None:
        self.c = c
        self.k = 0
    def __iter__(self) -> "Hand":
        return self
    def __next__(self) -> int:
        if self.k == 5:
            raise StopIteration
        self.k += 1
        self.c.bend(self.k)
        return self.k

curve = Curve()
total = 0.0
rounds = 0
for y, k in zip(reversed(curve.ys), Hand(curve)):
    total += y * k
    rounds += 1
print(rounds, total, len(curve.ys), curve.ys[0])
