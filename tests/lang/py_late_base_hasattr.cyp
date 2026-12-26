# hasattr() and getattr() with a default ask for a field of the base class before super().__init__() has made it
class Kid:
    v: int
    def __init__(self, v: int) -> None:
        self.v = v

class Base:
    def __init__(self) -> None:
        self.kids: list[Kid] = [Kid(1), Kid(2)]
        self.n = 0
    def ready(self) -> bool:
        return hasattr(self, "kids")
    def lines(self) -> str:
        if not self.ready():
            return "not ready"
        return f"{len(self.kids)} kids"

class Sub(Base):
    def __init__(self) -> None:
        self.before = self.lines()
        super().__init__()
        self.after = self.lines()

s = Sub()
b = Base()
s.n += 1
b.n += 1
for k in s.kids:
    k.v += 1
print(s.before, "|", s.after, "|", b.lines(), s.ready())
