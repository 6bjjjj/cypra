# Before super().__init__() the fields of the base class are missing: append, truth and index
class Kid:
    v: int
    def __init__(self, v: int) -> None:
        self.v = v

class Base:
    def __init__(self, n: int) -> None:
        self.kids: list[Kid] = []
        self.n = n
    def add(self, k: Kid) -> None:
        self.kids.append(k)
        k.v += 1
    def some(self) -> bool:
        return True if self.kids else False

class Early(Base):
    def __init__(self, first: Kid) -> None:
        self.state = "new"
        try:
            self.add(first)
            self.state = "added"
        except AttributeError:
            self.state = "not added"
        try:
            print(self.some())
        except AttributeError:
            print("nothing to test")
        super().__init__(3)

k = Kid(10)
e = Early(k)
print(e.state, k.v, e.some(), len(e.kids))
e.add(k)
b = Base(1)
b.add(k)
print(e.kids[0].v, len(b.kids), b.some(), e.n + b.n)
