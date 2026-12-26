# Objects without headers together with what else changes how objects lie in memory: lists whose header is a part of the object, regions of
# garbage that is given back at once, copies, tagged references.
import copy
from dataclasses import dataclass

class Bag:                                  # a number in front of a list that belongs to the object
    def __init__(self, n: int):
        self.n = n
        self.xs = [i * n for i in range(3)]
        self.names = [str(n)]
    def total(self) -> int:
        return self.n + sum(self.xs) + len(self.names[0])

class Shelf:                                # two numbers and a list whose header is a part of the object, which has none itself
    def __init__(self, n: int):
        self.n = n
        self.m = -n
        self.items: list[Shelf] = []
    def add(self, x: Shelf) -> Shelf:
        self.items.append(x)
        return self
    def deep(self) -> int:
        return self.n + 2 * sum(x.deep() for x in self.items) + self.m // 3

@dataclass
class Dot:                                  # no references: it is copied and thrown away in loops
    x: int
    y: int

@dataclass
class Pair:
    a: Dot
    b: Dot | None

enum Tree:
    Leaf(value: int)
    Node(left: Tree, right: Tree)
    Held(bag: Bag, dot: Dot)
    Many(kids: list[Tree], label: str, weight: float)
    Nothing

def build(depth: int, seed: int) -> Tree:
    if depth == 0:
        match seed % 4:
            case 0: return Tree.Leaf(seed)
            case 1: return Tree.Held(Bag(seed), Dot(seed, -seed))
            case 2: return Tree.Nothing
            case _: return Tree.Many([Tree.Leaf(seed), Tree.Nothing], f"m{seed}", seed / 8)
    return Tree.Node(build(depth - 1, seed * 3 + 1), build(depth - 1, seed * 5 + 2))

def weigh(t: Tree) -> int:
    match t:
        case Leaf(v): return v
        case Node(l, r): return weigh(l) * 3 % 1000003 + weigh(r)
        case Held(b, d): return b.total() + d.x * d.y
        case Many(kids, label, w): return sum(weigh(k) for k in kids) + len(label) + int(w)
        case Nothing: return 1

def round_of(n: int) -> int:                # everything in here is garbage at the end of a round
    s = 0
    for i in range(n):
        p = Pair(Dot(i, i + 1), Dot(i * 2, 3) if i % 3 else None)
        q = copy.copy(p)
        q.a = copy.copy(p.a)
        q.a.x += 7
        b = q.b
        s += p.a.x * q.a.x + (b.y if b is not None else 100)
        g = Bag(i % 50)
        g.xs.append(i)
        s += g.total() + weigh(build(2, i % 11))
    return s

class Link:                                 # regions that make objects of known classes only
    def __init__(self, x: int, next: Link | None):
        self.x = x
        self.next = next
def chains(n: int) -> int:
    s = 0
    for i in range(n):
        head: Link | None = None
        for k in range(i % 40 + 4):
            head = Link(k * i, head)
        while head is not None:
            s = (s * 3 + head.x) % 1000000007
            head = head.next
    return s

def shelves(n: int) -> Shelf:
    top = Shelf(n)
    for i in range(n):
        top.add(shelves(i) if i < 6 else Shelf(i).add(Shelf(i + 1)))
    return top

def main():
    print(chains(30000))
    s = shelves(9)
    own = s.items
    print(s.deep(), len(own), own[8].items[0].n, sum(shelves(7).deep() for i in range(300)), s.deep())
    print(id(s) != id(s.items), len({id(x) for x in own} | {id(x.items) for x in own}))
    s.items[0].items.append(s)              # a cycle
    seen: set[int] = set()
    todo, count = [s], 0
    while todo:
        x = todo.pop()
        if id(x) not in seen:
            seen.add(id(x))
            count += 1
            todo += x.items
    print(count, str(own[0].items)[:9])

    kept = [build(6, i) for i in range(12)]
    print([weigh(t) for t in kept])
    print(round_of(20000))
    print([weigh(t) for t in kept] == [weigh(build(6, i)) for i in range(12)])

    b = Bag(4)
    c = copy.copy(b)
    c.n = 5
    c.xs.append(1000)                       # as in Python, both have the same list
    print(b.n, c.n, b.xs, c.xs, b.xs is c.xs)
    b.xs = [1]
    print(b.xs, c.xs, id(b) == id(c), id(b) == id(b.xs))

    d = Dot(1, 2)
    e = copy.copy(d)
    e.x = 9
    print(d, e, d == e, d is e, copy.copy(d) == d)
    bags = {i: Bag(i) for i in range(300)}
    for k in range(0, 300, 7):
        bags[k].xs += [k, k]
    print(sum(x.total() for x in bags.values()))
    print(Tree.Many([Tree.Leaf(1), Tree.Held(b, d)], "x", 0.5) != Tree.Nothing, type(b).__name__, type(d).__name__)

main()
