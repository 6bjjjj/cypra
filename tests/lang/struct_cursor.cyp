# methods whose names are shared with a struct that changes: the method itself only reads
struct Counter2:
    n: int = 0
    def next(self) -> int:
        self.n += 1
        return self.n
struct Node:
    v: int
    kids: list[int]
    def head(self) -> int: return self.first().next() if self.kids else 0
    def first(self) -> Cursor: return Cursor(self.kids, 0)
struct Cursor:
    xs: list[int]
    i: int
    def next(self) -> int:
        self.i += 1
        return self.xs[self.i - 1]
class Tree:
    def __init__(self): self.root = Node(1, [5, 6])
    @property
    def top(self) -> Node: return self.root
    def fresh(self) -> Node:
        n = Node(3, [8])
        return n
def main():
    t = Tree()
    c = Counter2()
    print(t.top.head(), t.root.head(), c.next())
    print(t.fresh().head())
main()
