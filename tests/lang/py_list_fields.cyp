# Lists in fields: their header may be a part of the object, which nobody may notice.
class Stack:
    def __init__(self):
        self.items: list[int] = []
        self.names: list[str] = ["a", "b"]
    def push(self, x: int): self.items.append(x)
    def pop(self) -> int: return self.items.pop()
    def size(self) -> int: return len(self.items)

s = Stack()
for i in range(100): s.push(i * i)
print(s.pop(), s.pop(), s.size(), sum(s.items), s.items[3], s.items[-1], s.names)
s.items.sort(reverse=True)
s.items.extend([7, 8])
s.items[2:5] = [1]
del s.items[0]
print(s.items[:6], len(s.items), 81 in s.items, s.items.index(81))

# made with the object, or while only one variable knows it
class Node:
    def __init__(self, id: int):
        self.id = id
        self.kids: list[Node] = []
        self.marks: list[str] = []

count = 0
def build(depth: int) -> Node:
    global count
    count += 1
    n = Node(count)
    if depth > 0: n.kids = [build(depth - 1) for _ in range(depth % 3 + 1)]
    if count % 5 == 0: n.marks = [str(count)] * 2
    return n
def total(n: Node) -> int: return n.id + sum([total(k) for k in n.kids]) + len(n.marks)
root = build(7)
print(count, total(root), len(root.kids), root.kids[0].id)

# a variable that knows an object from before
def late(flag: bool) -> list[int]:
    out: list[int] = []
    n = Node(1)
    first = n
    for i in range(3):
        if flag or i == 1: n = Node(10 + i)
        n.kids = [Node(i)]
        out.append(first.kids[0].id if first.kids else -1)
    return out
print(late(True), late(False))

# somebody else holds the old list
class Shared:
    def __init__(self): self.xs = [1, 2, 3]
    def renew(self) -> int:
        self.xs = [9]
        return 0
h = Shared()
old = h.xs
h.renew()
old.append(4)
print(old, h.xs)

class Loops:
    def __init__(self): self.xs = [1, 2, 3, 4]
    def renew(self) -> int:
        self.xs = [70, 80]
        return 1
    def loop(self) -> list[int]:
        seen: list[int] = []
        for x in self.xs:
            seen.append(x)
            if x == 2: self.renew()
        return seen
    def keep(self): self.xs = [x * 2 for x in self.xs if x % 2 == 0]
a = Loops()
print(a.loop(), a.xs)
a.keep()
print(a.xs)

class Inside:
    def __init__(self): self.xs = [1, 2, 3, 4]
    def renew(self) -> int:
        self.xs = [70, 80]
        return 1
    def add(self): self.xs.append(self.renew())
    def set(self): self.xs[self.renew()] = 5
    def get(self) -> int: return self.xs[3] + self.renew()
b = Inside()
b.add()
print(b.xs)
b.set()
print(b.xs)
b.xs = [1, 2, 3, 4]
print(b.get(), b.xs)

# only replaced, never given away: here the header can stay inside
class Buffer:
    def __init__(self, n: int):
        self.data = [0] * n
        self.done: list[list[int]] = []
    def flush(self):
        self.done.append(self.data[:])
        self.data = []
    def put(self, x: int):
        if len(self.data) >= 4: self.flush()
        self.data.append(x)
    def keep(self, least: int): self.data = [x for x in self.data if x >= least]
c = Buffer(2)
for i in range(11): c.put(i)
print(c.data, c.done)
c.keep(9)
print(c.data)
def fail(b: Buffer):
    try: b.data = [int(x) for x in "1 2 x".split()]
    except ValueError: print("not changed", b.data)
fail(c)

# base classes
class Base:
    def __init__(self): self.log: list[str] = []
    def note(self, t: str): self.log.append(t)
class Derived(Base):
    def __init__(self, n: int):
        super().__init__()
        self.nums = list(range(n))
        self.note("made")
    def reset(self): self.log = []
d = Derived(4)
d.note("x")
print(d.log, d.nums)
d.reset()
d.note("y")
print(d.log)

# a list lives on after its object
def lonely() -> list[int]: return Buffer(3).data
keep = [lonely() for _ in range(200)]
for k in keep: k.append(5)
print(sum([len(k) for k in keep]), keep[17])

# generators, closures, keys
class Gen:
    def __init__(self): self.xs = [1, 2, 3]
    def each(self):
        for x in self.xs: yield x
    def renew(self): self.xs = [8]
g = Gen()
got: list[int] = []
for x in g.each():
    got.append(x)
    if x == 1: g.renew()
print(got, g.xs)

class Keyed:
    def __init__(self): self.xs = [3, 1, 2]
    def key(self, x: int) -> int:
        self.ys = [x]
        return x
    def sort(self) -> list[int]: return sorted(self.xs, key=lambda x: self.key(x))
    ys: list[int] = []
k = Keyed()
print(k.sort(), k.xs, k.ys)

class Eq:
    def __init__(self, v: int):
        self.v = v
        self.xs = [v]
    def __eq__(self, o: object) -> bool:
        if isinstance(o, Eq):
            self.xs = [self.v, 0]
            return self.v == o.v
        return False
es = [Eq(1), Eq(2)]
print(Eq(2) in es, [e.xs for e in es])

many = [Stack() for _ in range(3000)]
for i, m in enumerate(many):
    for j in range(i % 7): m.push(j)
print(sum([m.size() for m in many]), sum([sum(m.items) for m in many]))
