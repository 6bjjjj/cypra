# The first object is made without the value, a later one with it: `x is None` must not be decided by the first one.
class Bag:
    def __init__(self, items=None, name=None, size=None):
        self.items = items if items is not None else []
        self.name = "none" if name is None else name
        self.size = size if size is not None else 7
a, b, c = Bag(), Bag([1, 2], "x", 3), Bag(size=2)
print(a.items, a.name, a.size, "|", b.items, b.name, b.size, "|", c.items, c.name, c.size)
class Tree:
    def __init__(self, parent=None):
        self.parent = parent
        self.depth = 0 if parent is None else parent.depth + 1
root = Tree()
print(root.depth, Tree(root).depth, Tree(Tree(root)).depth)
def kind(x=None): return "none" if x is None else "some"
xs = []
def first(): return xs[0] if xs else None
for i in range(2):
    print(kind(first()))
    xs.append(3)
seen = []
def add(x=None):
    seen.append(x)
    return 1 if x is None else 2
print(add(), add(5), seen)
class Node:
    def __init__(self, left=None, right=None, value=None):
        self.left = left if left is not None else None
        self.kids = [k for k in (left, right) if k is not None]
        self.value = 0 if value is None else value
leaf = Node()
top = Node(leaf, Node(value=4), 9)
print(leaf.value, top.value, len(top.kids), top.left is leaf, top.kids[1].value)
class Opt:
    def __init__(self, a=None, b=None):
        while a is None:
            a = 1
            break
        self.a = a
        self.b = "no" if b is None else f"b={b}"
        self.both = a is not None and b is not None
o = [Opt(), Opt(2), Opt(b=2.5), Opt(3, 1.5)]
print([(x.a, x.b, x.both) for x in o])
