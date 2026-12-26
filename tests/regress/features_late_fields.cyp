# Fields that an object may lack print only when it has them; a field that __init__ always sets has no hidden flag.
class Layer:
    def __init__(self, k: int): self.k = k
    def forward(self, x: list[float]) -> float:
        self.x = x
        self.n = len(x)
        return sum(x) * self.k
class Node:
    def __init__(self, v): self.v = v
a = Layer(2)
print(a)
print(a.forward([1.0, 2.5]), a)
b = Node(1)
b.next = Node(2)
print(b, b.next.v, hasattr(b, "next"), hasattr(b.next, "next"))
del b.next
print(b)
try:
    print(b.next.v)
except AttributeError as e:
    print("AttributeError:", e)
