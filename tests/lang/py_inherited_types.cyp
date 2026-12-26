# A field that a subclass annotates in __init__ is the same field that the base class and its methods use, and the one that code outside sets.
class Node:
    def __init__(self, value: int): self.value = value
    def show(self) -> str: return f"{type(self).__name__}({self.value})"
class Heavy(Node):
    def __init__(self, value: int):
        super().__init__(value)
        self.friend: Heavy | None = None
        self.tags: list[int] = []
        self.name: str = "h"
        self.count: int = 1
class Other(Node):
    def __init__(self, value: int):
        super().__init__(value)
        self.link: Node | None = None

def narrowed(nodes: list[Node], heavy: list[Heavy]) -> int:
    for k, n in enumerate(nodes):
        if isinstance(n, Heavy):
            n.friend = heavy[k % len(heavy)]
            n.tags = [k, k + 1]
            n.name = "x" * k
            n.count += k
    total = 0
    for n in nodes:
        if isinstance(n, Heavy) and n.friend is not None: total += n.friend.value * 1000 + len(n.tags) + len(n.name) + n.count + sum(n.friend.tags)
    return total
heavy = [Heavy(i) for i in range(4)]
print(narrowed([heavy[0], Node(7), heavy[2], Other(3), heavy[3]], heavy), heavy[2].friend is heavy[2], heavy[3].name)

# objects of the base class get the attribute from outside, and so do those of all subclasses
def everywhere(nodes: list[Node]) -> int:
    for k, n in enumerate(nodes): n.link = nodes[k - 1]
    return sum(n.link.value * (k + 1) for k, n in enumerate(nodes))
print(everywhere([Node(5), Other(6), heavy[1], Other(8)]))

# the base class stores another type
class A:
    def __init__(self): self.x = 7
    def get(self): return self.x
class B(A):
    def __init__(self):
        super().__init__()
        self.x: float = 1.5
class C(B):
    def half(self): return self.x / 2
    def get(self): return super().get() * 4
print(A().get() == 7, B().get(), B().x, C().get(), C().half())       # == : a field with ints and floats holds floats, see FAULTS.md
b = B()
b.x += 0.25
print(b.get(), [o.get() * 2.0 for o in (A(), b, C())])
