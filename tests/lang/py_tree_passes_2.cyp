# Passes that can and that cannot be made at once: depth + 1 as an argument, large values passed down, results that are used in between.
class Vec:
    def __init__(self, x: float, y: float, z: float):
        self.x = x
        self.y = y
        self.z = z

class Part:
    def __init__(self, n: int, x: float):
        self.n = n
        self.x = x
        self.y = 0.0
        self.level = 0
        self.mark = 0
        self.parts: list[Part] = []
    def place(self, a: float, b: float, depth: int):
        self.y = a * self.x + b
        self.level = depth
        for p in self.parts: p.place(self.y, b * 0.5, depth + 1)
    def label(self, kind: int, by: int):
        self.mark = (self.n ^ kind) & 255
        for p in self.parts: p.label(kind, by - 3)
    def low(self, least: int):
        if self.level < least: self.mark = 0
        for p in self.parts: p.low(least)
    def sum(self) -> int:
        n = self.mark + self.level
        for p in self.parts: n += p.sum()
        return n
    def deepest(self) -> int: return max([self.level] + [p.deepest() for p in self.parts])

def grow(n: int, wide: int) -> Part:
    p = Part(n, n * 0.125)
    if n > 1:
        for i in range(wide): p.parts.append(grow(n // 2 - i, wide))
    return p

tree = grow(200, 2)
seen: list[int] = []
for k in range(6):
    tree.place(1.0, 0.5 * k, k * 10)
    tree.label(k * 37, 100)
    tree.low(k * 10 + 2)
    seen.append(tree.sum())
print(seen, tree.deepest())

# the start is too large for this: one pass after the other
tree.place(0.5, 0.25, 4611686018427387904)
tree.label(1, -4611686018427387905)
print(tree.mark, tree.deepest() - 4611686018427387904)

# the same object under two names, and passes of two trees
other = tree
tree.place(0.0, 1.0, 0)
other.label(3, 0)
print(tree.sum() == other.sum(), other.sum())
second = grow(50, 3)
tree.label(5, 0)
second.label(5, 0)
tree.low(3)
print(tree.sum(), second.sum())

# a variable that changes in between
walk = tree
walk.place(1.0, 2.0, 1)
walk = second
walk.label(7, 7)
x = walk.sum()
walk = tree
walk.low(2)
x += walk.sum()
print(x)

# taken apart and put together again: an object could be in two lists
def move(a: Part, b: Part): b.parts.append(a.parts.pop())
m, n = grow(9, 2), grow(6, 1)
move(m, n)
move(n, m)
for t in [m, n]:
    t.place(0.5, 1.5, 0)
    t.label(9, 9)
    print(t.sum())
