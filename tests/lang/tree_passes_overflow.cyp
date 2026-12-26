# Several passes made at once: an error of the last one comes when the others are done everywhere, with its own place in the program.
class Node:
    v: float
    w: float = 0.0
    n: int = 0
    kids: list[Node] = []
    def scale(self, f: float):
        self.w = self.v * f
        for k in self.kids: k.scale(f * 2)
    def number(self, x: int):
        self.n = x & 1023
        for k in self.kids: k.number(x ^ 5)
    def total(self) -> int: return int(self.w) + self.n + sum(k.total() for k in self.kids)

def build(depth: int, v: float) -> Node:
    n = Node(v)
    n.kids = [build(depth - 1, v + i) for i in range(3)] if depth > 0 else []
    return n
def ws(n: Node) -> float: return n.w + sum(ws(k) for k in n.kids)
def ns(n: Node) -> int: return n.n + sum(ns(k) for k in n.kids)

root = build(3, 1.0)
for f in [1.0, 1e17, 1e18, 1e300]:
    total = -1
    root.scale(0.0)
    try:
        root.scale(f)
        root.number(int(f) & 255 if f < 1e18 else 77)
        total = root.total()
    except OverflowError as e: print("OverflowError", e)
    print(total, ws(root) > f, ns(root))
root.scale(1e19)
root.number(3)
print(root.total())
