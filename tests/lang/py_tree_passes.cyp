# Several passes over one tree may be made at once; nobody may notice.
class Node:
    def __init__(self, id: int, v: float):
        self.id = id
        self.v = v
        self.w = 0.0
        self.depth = 0
        self.kids: list[Node] = []
    def shift(self, by: float, only: int):
        if self.id % 3 == only: self.v = by - self.v
        for k in self.kids: k.shift(by, only)
    def spread(self, parent: float, depth: int):
        self.w = parent * 0.5 + self.v
        self.depth = depth
        for k in self.kids: k.spread(self.w, depth + 1)
    def total(self) -> int: return int(self.w * 8) + self.depth + sum([k.total() for k in self.kids])
    def largest(self) -> float:
        m = self.w
        for k in self.kids:
            x = k.largest()
            if x > m: m = x
        return m
    def count(self) -> int:
        n = 1
        for k in self.kids: n += k.count()
        return n
    # what the children get is changed by a later pass
    def down(self, x: float):
        self.w = x
        for k in self.kids: k.down(self.v)
    def clear(self):
        self.v = 1.0
        for k in self.kids: k.clear()

made = 0
def build(depth: int) -> Node:
    global made
    made += 1
    n = Node(made, made * 0.25)
    if depth > 0: n.kids = [build(depth - 1) for _ in range(1 + (made * 7) % 4)]
    return n

root = build(7)
total = 0
for step in range(5):
    root.shift(step * 1.5, step % 3)
    root.spread(1.0, step)
    total += root.total()
print(made, total, root.largest(), root.count())
root.down(3.0)
root.clear()
print(root.total(), root.largest())
root.clear()
root.down(3.0)
print(root.total(), root.largest())
root.spread(2.0, 0)
last = root.total()
root.shift(1.0, 1)
again = root.total()
print(last, again)

# the last pass fails: everything before it has been done, everywhere
def spoil(n: Node, at: int) -> bool:
    if n.id == at:
        n.v = float("nan")
        return True
    for k in n.kids:
        if spoil(k, at): return True
    return False
def sums(n: Node) -> list[float]:
    out = [0.0 if n.w != n.w else n.w]
    for k in n.kids: out.extend(sums(k))
    return out
for at in [1, 5, made]:
    small = build(3)
    first = small.id
    spoil(small, first + at % 5)
    kept = -1
    try:
        small.shift(0.5, 0)
        small.spread(1.0, 1)
        kept = small.total()
    except ValueError as e: print("ValueError", e)
    s = sums(small)
    print(kept, len(s), round(sum(s), 6), small.depth, small.kids[-1].depth)

# the same node twice: the passes must stay apart
class Shared:
    def __init__(self, v: int):
        self.v = v
        self.w = 0
        self.kids: list[Shared] = []
    def add(self, x: float):
        self.v = 3 - self.v
        for k in self.kids: k.add(x)
    def copy(self, x: int):
        self.w = self.v & x
        for k in self.kids: k.copy(x)
    def sum(self) -> int: return (self.w & 1023) + sum([k.sum() for k in self.kids])
a = Shared(1)
b = Shared(2)
c = Shared(4)
b.kids.append(c)
a.kids.append(b)
a.kids.append(c)
a.add(0.0)
a.copy(-1)
print(a.sum(), a.w, b.w, c.w)

# built with append, every object once
class Item:
    def __init__(self, v: float):
        self.v = v
        self.s = 0.0
        self.parts: list[Item] = []
    def scale(self, f: float):
        self.v = self.v * f
        for p in self.parts: p.scale(f * 0.5)
    def gather(self, x: float):
        self.s = self.v + x
        for p in self.parts: p.gather(self.s)
    def far(self) -> float:
        t = self.s
        for p in self.parts: t += p.far()
        return t
def items(n: int) -> Item:
    top = Item(1.0)
    for i in range(n):
        p = Item(float(i))
        for j in range(i % 4): p.parts.append(Item(j * 0.5))
        top.parts.append(p)
    return top
t = items(20)
for i in range(3):
    t.scale(1.5)
    t.gather(1.0)
    r = t.far()
    print(r)

# a pass in between that is not one of them
class Log:
    def __init__(self, n: int):
        self.n = n
        self.m = 0
        self.kids: list[Log] = []
    def one(self, x: int):
        self.m = self.n & x
        for k in self.kids: k.one(x)
    def show(self, out: list[int]):
        out.append(self.m)
        for k in self.kids: k.show(out)
    def two(self) -> int: return self.m % 100 + sum([k.two() for k in self.kids])
l = Log(5)
l.kids = [Log(6), Log(7)]
l.kids[0].kids = [Log(9)]
out: list[int] = []
l.one(6)
l.show(out)
l.one(3)
x = l.two()
print(out, x)
