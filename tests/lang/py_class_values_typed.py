# In a program of Python the default value of a field with a type, too, is calculated once, when the class is made.
from dataclasses import dataclass, field
log: list[str] = []
def make(n: str) -> int:
    log.append(n)
    return len(log)
class Place:
    def __init__(self, x: int) -> None: self.x = x
START = 3
class A:
    c: int = make("c")
    d: int = START * 2 + 1
    place: Place = Place(1)
    def move(self) -> None: self.place.x += 1
START = 10
a, b = A(), A()
a.move()
print(a.c, b.c, A.c, a.d, b.d, b.place.x, a.place is b.place, log)
a.c = 9; a.place = Place(7); b.move()
print(a.c, b.c, A().c, a.place.x, b.place.x, A().place.x, log)
@dataclass
class D:
    n: int = make("n")
    k: int = START
    xs: list[int] = field(default_factory=lambda: [make("each")])
    m: int = field(default=make("m"))
START = 12
print(D(), D(), D(1).m, D.n, D.k, log[-5:])
