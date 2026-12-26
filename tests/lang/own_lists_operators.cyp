# Lists that only their function knows, in functions that call themselves through an operator or a sort: `==` of two lists calls __eq__ of their
# elements. Every call that waits has its lists on the stack, so they must be small there: with 512 bytes for each this needs 130 MB.
class Node:
    v: int
    kids: list[Node]
    def __init__(self, v: int, kids: list[Node]):
        self.v = v
        self.kids = kids
    def __eq__(self, o: Node) -> bool:
        a: list[int] = []
        b: list[int] = []
        c: list[int] = []
        d: list[int] = []
        for k in range(self.v % 9):
            a.append(k)
            b.append(k * self.v)
            c.append(k ^ o.v)
            d.append(k * o.v)
        a.reverse()
        c.reverse()
        same = self.kids == o.kids
        return same and b == d and len(a) == len(c)

def chain(n: int, last: int) -> Node:
    x = Node(last, [])
    for i in range(n): x = Node(i, [x])
    return x

def order(x: Node) -> int:
    low: list[int] = []
    for k in x.kids: low.append(k.v % 5)
    x.kids.sort(key=order)
    return sum(low) + x.v

print(chain(60000, 1) == chain(60000, 1), chain(60000, 1) == chain(60000, 2), chain(3, 1) == chain(4, 1))
root = Node(3, [Node(2, [Node(9, []), Node(1, [])]), Node(1, [Node(5, [])]), chain(50, 7)])
print(order(root), [k.v for k in root.kids], [k.v for k in root.kids[1].kids])
