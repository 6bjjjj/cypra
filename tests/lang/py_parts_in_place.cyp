# parts of lists that live in the frame: the body of the loop makes the next list in the same place
def a() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(2):
        for y in xs:
            xs = [y, y + 1, y + 2]
            s = s * 10 + y
    return s
def b() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(3):
        ys = xs
        xs = [i, 5, 6]
        for y in ys: s = s * 10 + y
    return s
def c() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(2):
        for k, y in enumerate(reversed(xs)):
            xs = [y, y + 1, y + 2]
            s = s * 10 + y
    return s
def d() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(2):
        for k, y in zip(xs, xs[1:]):
            xs = [y, y + 1, y + 2]
            s = s * 10 + y
    return s
def e() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(2):
        it = iter(xs)
        for y in it:
            xs = [y, y + 1, y + 2]
            s = s * 10 + y
    return s
def f() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(2):
        for y in [z + 1 for z in xs[1:]]:
            xs = [y, y + 1, y + 2]
            s = s * 10 + y
    return s
def g() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(2):
        for y in (z + 1 for z in xs[1:]):
            xs = [y, y + 1, y + 2]
            s = s * 10 + y
    return s
def h() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(3):
        for y in xs[1:]:
            if y > 1:
                xs = [y, i, 6]
                break
        for y in reversed(xs[:2]):
            xs = [y, i + 1, 7]
            s = s * 10 + y
    return s
def k() -> str:
    xs = ["a", "b", "c"]
    s = ""
    for i in range(2):
        for y in xs[1:]:
            xs = [y, y + "5", y + "6"]
            s += y
    return s
def l() -> int:
    xs = [1, 2, 3]
    s = 0
    i = 0
    while i < 2:
        for x, y in zip(xs[1:], xs[:2]):
            xs = [y, 5, x]
            s = s * 10 + y + x
        i += 1
    return s
def m() -> int:
    xs = (1, 2, 3)
    s = 0
    for i in range(2):
        for y in xs[1:]:
            xs = (y, 50, 60)
            s = s * 100 + y
    return s
for q in [a, b, c, d, e, f, g, h, l, m]: print(q())
print(k())

# the same with a function per shape: a literal in a field, a literal that another variable gets, texts, and a loop from the end
def first_shape() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(2):
        for y in xs[1:]:
            xs = [y, 5, y + 1]
            s = s * 10 + y
    return s
class Three:
    def __init__(self):
        self.items: list[int] = [1, 2, 3]
    def run(self) -> int:
        s = 0
        for i in range(3):
            for y in self.items[1:]:
                self.items = [y, y + 4, y + 1]
                s = s * 7 + y
        return s
def by_other() -> int:
    xs = [1, 2, 3]
    s = 0
    for i in range(3):
        ys = xs
        for y in xs[:2]:
            ys = [y + 1, y + 5, y + 2]
            s = s * 10 + y
        xs = ys
    return s
def of_texts() -> str:
    xs = ["a", "b", "c"]
    s = ""
    for i in range(3):
        for y in xs[1:]:
            xs = [y + "1", y + "2", y + "3"]
            s += y + " "
    return s
def from_end() -> int:
    xs = [1, 2, 3, 4]
    s = 0
    for i in range(3):
        for y in reversed(xs[1:]):
            xs = [y, 5, y + 1, y + 2]
            s = s * 10 + y
    return s
print(first_shape(), Three().run(), by_other(), of_texts(), from_end())
