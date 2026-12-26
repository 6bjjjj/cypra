# error: expected
class Box[T]:
    items: list[T] = []
    def add(self, x: T): self.items.append(x)
b: Box[int] = Box()
b.add(1)
b.add("text")
