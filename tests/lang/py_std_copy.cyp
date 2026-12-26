from copy import copy, deepcopy
from collections import Counter, deque
a = [[1], [2]]
b, c = copy(a), deepcopy(a)
a[0].append(5)
print(a, b, c, b[0] is a[0], c[0] is a[0])
class Node:
    def __init__(self, v, next=None):
        self.v = v
        self.next = next
        self.tags = []
    def __repr__(self): return f"Node({self.v}, {self.tags})"
class Leaf(Node):
    def __init__(self, v):
        super().__init__(v)
        self.extra = "x"
    def __repr__(self): return f"Leaf({self.v}, {self.tags}, {self.extra})"
n = Node(1)
n.tags.append("t")
s, d = copy(n), deepcopy(n)
n.tags.append("u")
n.v = 2
print(n, s, d, s is n)
m = Node(5, n)
n.next = m
q = deepcopy(m)
r = q.next
if r is not None: print(r.next is q, r is n, q.v, r.v)
nodes = [Leaf(1), Node(2)]
nn = [copy(x) for x in nodes] + deepcopy(nodes)
nn[0].v = 9
print(nodes, nn)
row = [0] * 2
grid = [row, row]
g = deepcopy(grid)
g[0][0] = 1
print(g, grid, g[0] is g[1])
print(copy({"a": [1]}), deepcopy({"a": [1], "b": [2, 3]}), copy({1, 2}), deepcopy((1, [2])), copy("x"), deepcopy(5), copy(Counter("aab")), deepcopy(deque([1, 2], maxlen=3)))
class P:
    def __init__(self, n): self.n = n
    def __copy__(self): return P(self.n + 100)
    def __deepcopy__(self, memo): return P(self.n + 1000)
print(copy(P(1)).n, deepcopy(P(1)).n)
