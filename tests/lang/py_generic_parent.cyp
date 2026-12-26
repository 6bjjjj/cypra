class A[T]:
    def __init__(self):
        self.items: list[T] = []
        self.four = [0, 0, 0, 0]
        self.big = [7] * 10
    def put(self, x: T): self.items.append(x)
    def lens(self): return (len(self.four), len(self.big), sum(self.big))
    def set_a(self): self.big = [1, 1, 1]

class B[T](A[T]):
    def __init__(self):
        super().__init__()
        self.n = 0
    def size(self): return len(self.four)
    def shrink(self): self.four = [1, 2]
    def grow(self): self.four.append(3)
    def bigs(self): return (len(self.big), self.big[-1])

class C[T](B[T]):
    def __init__(self):
        super().__init__()
        self.own = [5, 5]
    def cut(self): self.four.pop()
    def sizes(self): return (len(self.four), len(self.own), len(self.big))

b = B()
b.put(5)
print(b.size(), len(b.four), b.lens(), b.bigs())
b.shrink()
print(b.size(), len(b.four), b.lens())
b.grow()
print(b.size(), len(b.four), b.lens(), b.four)
b.set_a()
print(b.lens(), b.bigs())
c = C()
c.put("x")
c.cut()
print(c.sizes(), c.size(), c.lens(), c.bigs(), c.four)
d = C()
d.put(2.5)
d.grow()
d.set_a()
print(d.sizes(), d.size(), d.lens(), d.bigs(), d.four)
e = A()
e.put(1)
print(e.lens(), e.four)
