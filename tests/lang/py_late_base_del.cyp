# del of a list field that the base class has made, through a variable of the subclass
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

class Sub(Base):
    def __init__(self) -> None:
        super().__init__()
        self.tag = "sub"

def main() -> None:
    s = Sub()
    b = Base()
    for x in b.kids:
        x.v += 1
    s.n = b.n + 1
    print(s.count(), b.count())
    del s.kids
    try:
        print(s.count())
    except AttributeError:
        print("gone", s.tag)
    print(b.count(), b.kids[1].v)

main()
