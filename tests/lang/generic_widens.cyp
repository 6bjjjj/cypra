# An object of a generic class without written type arguments takes values of several classes, as a list does
class Base:
    def name(self) -> str: return "base"
class A(Base):
    def name(self) -> str: return "a"
class B(Base):
    def name(self) -> str: return "b"
class Box[T]:
    items: list[T] = []
    def add(self, x: T): self.items.append(x)
    def first(self) -> T: return self.items[0]
b = Box()
b.add(A())
b.add(B())
b.add(Base())
print([x.name() for x in b.items], b.first().name())
def f():
    c = Box()
    c.add(1)
    c.add(2.5)
    return sum(c.items)
print(f())
class Game:
    def __init__(self):
        self.all = Box()
        self.all.add(B())
        self.all.add(A())
    def names(self) -> str: return "".join(x.name() for x in self.all.items)
print(Game().names())
