# An object that stores an attribute of its own hides that of its class, also for the methods of the class above and when both classes have one
class Base:
    table: list[int] = [10, 20]
    name = "base"
    def total(self) -> int:
        return sum(self.table)
    def add(self, v: int) -> None:
        self.table.append(v)
    def say(self) -> str:
        return f"{self.name} {len(self.table)}"

class Child(Base):
    table: list[int] = [100, 200]
    name = "child"

class Grandchild(Child):
    pass

xs = [1, 2]
Base.table = xs
c = Child()
c.table = [3]
print(c.total(), c.table, Child().total(), Base().total(), Child.table, Base.table)
c.add(4)
Child().add(300)
Base().add(5)
print(c.table, Child.table, Base.table, xs)
g = Grandchild()
print(g.total(), g.say())
g.table = xs
g.add(6)
print(g.total(), g.say(), xs, Grandchild().total())
b = Base()
b.name = "mine"
g.name = "young"
print(b.say(), g.say(), c.say(), Base().say(), Child.name, Base.name)
Child.name = "changed"
print(c.say(), g.say(), Grandchild().say(), Base().say())
for x in (Base(), c, g, Child()):
    print(x.say(), x.total(), end="; ")
print()
