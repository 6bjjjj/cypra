# An attribute of a class is seen through its objects until they store one of their own; another class that sets an attribute of the same name has nothing to do with it.
class Registry:
    items = []
    def add(self, x: int) -> None: self.items.append(x)
class Cart:
    def __init__(self) -> None: self.items = [0]
a, b = Registry(), Registry()
a.add(1)
b.add(2)
print(a.items, b.items, a.items is b.items, Cart().items, Registry.items)

class Shape:
    sides = 0
    names = ["x"]
    label = "shape"
    def __init__(self, k: int) -> None:
        if k > 0: self.sides = k
    def grow(self) -> None: self.sides += 1
    def rename(self, s: str) -> None: self.label = s
class Tri(Shape):
    sides = 3
s, big, t = Shape(0), Shape(4), Tri(0)
print(s.sides, big.sides, t.sides, Shape.sides, Tri.sides)
Shape.sides = 7
print(s.sides, big.sides, t.sides, Shape.sides, Tri.sides)
s.grow()
t.grow()
print(s.sides, big.sides, t.sides, Shape.sides, Tri.sides)
Shape.sides = 9
fresh = Shape(0)
print(s.sides, fresh.sides, hasattr(fresh, "sides"), getattr(fresh, "sides", -1))
del s.sides
print(s.sides)
fresh.names.append("y")
print(Shape.names, Tri.names, t.names is s.names)
Shape.label = "form"
s.rename("mine")
print(s.label, fresh.label, t.label, Tri.label)

# a counter of the class that an object copies when it changes it
class Counter:
    count = 0
    step = 1
    def __init__(self) -> None:
        Counter.count += self.step
        self.number = self.count
    def own(self) -> int:
        self.count += 10
        return self.count
class Fast(Counter):
    step = 5
c1, c2, c3 = Counter(), Counter(), Fast()
print(c1.number, c2.number, c3.number, Counter.count, c1.count, Fast.count)
print(c1.own(), c1.count, c2.count, Counter.count)
Counter.count = 0
print(c1.count, c2.count, c3.count)

# read in the constructor before the object has its own
class Level:
    depth = 1
    def __init__(self, more: int) -> None:
        self.depth = self.depth + more
Level.depth = 5
print(Level(2).depth, Level.depth)
