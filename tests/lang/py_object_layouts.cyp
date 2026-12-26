# Objects without a header in memory (compiler: cgen/enums.rs): classes without base class, subclasses and use of hash(). Nobody can tell.
from dataclasses import dataclass

class Pair:                             # two references: 16 bytes instead of 32
    def __init__(self, l, r):
        self.l = l
        self.r = r

class Leaf:                             # only numbers: the collector never looks at one
    def __init__(self, a: int, b: float):
        self.a = a
        self.b = b
    def __repr__(self): return f"Leaf({self.a}, {self.b})"
    def add(self, n: int):
        self.a += n
        return self

class Node:
    def __init__(self, name: str):
        self.name = name
        self.next: "Node | None" = None
        self.seen = False

class Late:                             # fields that not every object has
    def __init__(self, n: int):
        self.n = n
    def more(self, s: str):
        self.text = s
        self.count = self.n * 2

class Table:                            # a list that lives inside of its object
    def __init__(self):
        self.cells = [0] * 4
        self.name = "t"
    def put(self, i: int, v: int): self.cells[i] = v

@dataclass
class Stack:                            # nothing but a list, whose header may be a part of the object
    items: list[int]
class Grid:
    def __init__(self):
        self.cells = [0, 0, 0]
        self.n = 0
class Box[T]:                           # Box[int] has a subclass, Box[float] has none
    def __init__(self, v: T): self.v = v
    def show(self) -> str: return f"<{self.v}>"
class Loud[T](Box[T]):
    def show(self) -> str: return super().show().upper() + "!"

class Shape:
    def area(self) -> float: return 0.0
class Square(Shape):
    def __init__(self, w: float): self.w = w
    def area(self) -> float: return self.w * self.w
class Disk(Shape):
    def __init__(self, r: float): self.r = r
    def area(self) -> float: return 3 * self.r * self.r

class Key:                              # equal by value
    def __init__(self, k: int): self.k = k
    def __eq__(self, o): return self.k == o.k
    def __hash__(self): return hash(self.k)
class Hashed:                           # hash() of the object itself
    def __init__(self, k: int): self.k = k

@dataclass(order=True)
class Card:
    rank: int
    suit: int

class Count:
    total = 0
    def __init__(self): Count.total += 1

def tree(d: int):
    return Pair(tree(d - 1), tree(d - 1)) if d else Pair(None, None)
def size(p) -> int: return 0 if p is None else 1 + size(p.l) + size(p.r)

def main():
    print(size(tree(10)))
    keep = [tree(5) for _ in range(50)]
    for _ in range(200): tree(7)
    print(sum([size(t) for t in keep]))

    leaves = [Leaf(i, i / 2) for i in range(1000)]
    for x in leaves[::7]: x.add(1000)
    print(leaves[:3], leaves[0] == leaves[0], leaves[0] == leaves[1], sum([x.a for x in leaves]), type(leaves[0]).__name__)
    same = leaves[5]
    print(same is leaves[5], same is not leaves[6], leaves.index(same), same in leaves, Leaf(5, 2.5) in leaves)

    # objects as keys: by identity
    ns = [Node(f"n{i}") for i in range(100)]
    for a, b in zip(ns, ns[1:]): a.next = b
    ns[-1].next = ns[0]
    seen = set()
    n = ns[3]
    while n not in seen:
        seen.add(n)
        if n.next is not None: n = n.next
    where = {x: i for i, x in enumerate(ns)}
    print(len(seen), n.name, where[ns[42]], where.get(Node("n42")), sorted([x.name for x in seen])[:4], len({(x, 1) for x in ns + ns}))
    ks = {Key(i % 5): i for i in range(20)}
    print(len(ks), ks[Key(3)], Key(1) == Key(1), Key(1) is Key(1))
    hs = [Hashed(i) for i in range(5)]
    print(hash(hs[0]) == hash(hs[0]), len({hash(x) for x in hs}), hs[2] in set(hs))

    # missing attributes
    p, q = Late(4), Late(5)
    p.more("x")
    print(p.text, p.count, hasattr(p, "text"), hasattr(q, "text"), getattr(q, "count", -1))
    for x in (p, q):
        try: print(x.text, x.count)
        except AttributeError as e: print(e)
    del p.text
    print(hasattr(p, "text"))

    ts = [Table() for _ in range(3)]
    for i, t in enumerate(ts): t.put(i, i + 1)
    print([t.cells for t in ts], ts[1].cells[1], ts[0].name)

    st, gr = Stack([]), Grid()
    st.items.append(3)
    gr.cells[1] = 5
    print(st, id(st) != id(st.items), id(gr) != id(gr.cells), len({id(x) for x in [st, Stack([])]}), gr.cells)

    print(Box(1).show(), Loud("a").show(), Box(2.5).show(), Loud(3).show(), Box("q").show())
    xs: list[Box[str]] = [Box("x"), Loud("y")]
    print([x.show() for x in xs])
    shapes: list[Shape] = [Square(2.0), Disk(1.0), Shape()]
    print([s.area() for s in shapes], [type(s).__name__ for s in shapes], isinstance(shapes[0], Square))
    print(sorted([Card(3, 1), Card(2, 9), Card(3, 0)]), Card(1, 2) < Card(1, 3), Card(1, 2) == Card(1, 2), max(Card(1, 1), Card(0, 5)))
    for _ in range(3): Count()
    print(Count.total)

    # bound methods and closures keep their objects
    fs = [x.add for x in leaves[:3]]
    last = Leaf(100, 1.0).add
    junk = [Leaf(i, 0.0) for i in range(5000)]
    print([f(1).a for f in fs], last(1).a, len(junk))
main()
