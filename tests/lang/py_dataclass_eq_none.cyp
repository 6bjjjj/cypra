# == of dataclass objects where one side or both may be None, in every order and place
from dataclasses import dataclass

@dataclass
class P:
    x: int
    next: "P | None" = None
@dataclass(order=True)
class Q:
    x: int
    name: str = "q"
@dataclass
class Sub(P):
    z: int = 0
@dataclass
class Box:
    p: "P | None" = None
    q: "Q | None" = None

def maybe(p: P, yes: bool) -> P | None: return p if yes else None
def same(a, b) -> bool: return a == b
a, b = P(1), P(1)
box, empty = Box(a, Q(3)), Box()
print(a == box.p, box.p == a, b == box.p, box.p == b, a == empty.p, empty.p == a, empty.p == empty.p, box.p == empty.p, box.p == Box(b).p)
print(a != box.p, box.p != a, a != empty.p, empty.p != a, Q(3) == box.q, box.q == Q(3), Q(4) == box.q, Q(3) == empty.q, a == None, None == a)
print(a == maybe(b, True), a == maybe(b, False), same(a, maybe(b, True)), same(maybe(b, True), a), same(a, None), same(maybe(a, False), None))
print(box.p in [a, b], a in [box.p, empty.p], empty.p in [box.p, empty.p], [box.p, None].index(None), [empty.p, box.p].count(a))
print(box == Box(b, Q(3)), box == empty, box == Box(b), Sub(1) == Sub(1), a == Sub(1), Sub(1) == a)
node = P(3)
a.next = node
tail = a.next
print(node == a.next, a.next == node, tail == a.next, node == tail, P(3) == a.next, P(4) == a.next, P(1, P(3)) == a, a == P(1, a.next), P(1, node) == box.p)
