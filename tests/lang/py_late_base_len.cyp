# A method that runs before super().__init__() finds that the fields of the base class are missing
class Kid:
    v: int
    def __init__(self, v: int) -> None:
        self.v = v

class Base:
    def __init__(self) -> None:
        self.kids: list[Kid] = [Kid(1), Kid(2)]
        self.n = 0
    def count(self) -> int:
        return len(self.kids)
    def total(self) -> int:
        t = 0
        for k in self.kids:
            t += k.v
        return t

class Sub(Base):
    def __init__(self) -> None:
        self.log: list[str] = []
        try:
            self.log.append(f"count {self.count()}")
        except AttributeError:
            self.log.append("no count")
        try:
            self.log.append(f"total {self.total()}")
        except AttributeError:
            self.log.append("no total")
        super().__init__()

s = Sub()
b = Base()
for x in (s, b):
    x.n += 1
    x.kids[0].v += 5
print(s.log)
print(s.count(), s.total(), b.count(), b.total())
