# Arguments are evaluated from left to right, each one before the next can change what it was made of, and the first that fails raises.
from dataclasses import dataclass
@dataclass(frozen=True)
class Vec:
    x: float
    y: float
    def moved(self, dx: float, dy: float) -> "Vec": return Vec(self.x + dx, self.y + dy)
    def pick(self, i: int, j: int) -> float: return self.x * i + self.y * j
def errors() -> None:
    v = Vec(1.0, 2.0)
    xs, ns, zero = [1.0, 2.0], [1, 2], 0
    for k in range(6):
        try:
            if k == 0: print(v.moved(xs[4], 1.0 / zero))
            elif k == 1: print(v.pick(1 // zero, ns[9]))
            elif k == 2: print(v.pick(ns[9], 1 % zero))
            elif k == 3: print([v][k].pick(1 // zero, 2))
            elif k == 4: print(v.moved(1.0 / zero, xs[4]).moved(xs[5], 1.0))
            else: print(v.moved(xs[0], xs[1]), v.pick(ns[0], ns[1]))
        except (IndexError, ZeroDivisionError) as e: print(type(e).__name__, e)
def pick(xs: list[int], i: int) -> int: return xs[i] * 2 + 1
def store(xs: list[int], i: int, v: int) -> None: xs[i] = v
def pair(a: int, b: int) -> int: return a * 100 + b
def behind(b: "Board", xs: list[int]) -> int: return b.flip() * 0 + xs[0]
def three(a: int, b: int, c: int) -> str: return f"{a} {b} {c}"
class Board:
    def __init__(self) -> None:
        self.front = [1, 2, 3]
        self.back = [10, 20, 30]
        self.turn = 0
    def flip(self) -> int:
        self.front, self.back = self.back, self.front
        self.turn += 1
        return self.turn
    def third(self) -> int: return self.turn % 3
    def play(self) -> int: return pick(self.front, self.flip())
    def put(self) -> None: store(self.front, self.flip() % 3, 77)
    def quiet(self) -> None: store(self.front, self.third(), 5)
def lists() -> None:
    b = Board()
    print(b.play(), b.front)
    print(b.play(), b.front)
    b.put()
    b.quiet()
    print(b.front, b.back)
    print(pick(b.front, b.flip() - 3) + pick(b.back, b.flip() - 4), b.turn)
    print(behind(b, b.front), pair(b.turn, b.flip()), pair(b.flip(), b.turn))
    print([b.turn, b.flip(), b.turn], (b.turn, b.flip(), b.turn), {b.turn: b.flip(), 0: b.turn}, f"{b.turn} {b.flip()} {b.turn}")
    print(b.turn, b.flip(), b.turn)
def names() -> None:
    x = 3
    print("rising" if x < (x := x + 1) < 10 else "not", x)
    print(three(c=x, a=(x := 5), b=(x := x * 2)), x)
    print(x, (x := 1), x, [x, (x := 2), x], (x, (x := 3), x), {x: (x := 4), 5: x})
    print(f"{x} {(x := 7)} {x}", x + (x := 1) * x, (x := 8) - x, -x + (x := 9))
    print(max(x, (x := 10), x), min(x, (x := 2), x), x in [(x := 4), 2], x)
    s = "a"
    print(s + (s := "b") + s, s.join([(s := "c"), s]))
    if x < (x := 0) or x == 0: print("chain")
    f = lambda a, b=2: a - b
    print(f(b=x, a=(x := 6)), x)
errors()
lists()
names()
