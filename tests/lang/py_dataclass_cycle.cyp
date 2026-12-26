# == of dataclass objects that lead back to themselves: the same object is equal without a look inside, as in Python
from dataclasses import dataclass

@dataclass
class Node:
    data: int
    next: "Node | None" = None

@dataclass
class Pair:
    left: Node
    right: Node

a, b, c = Node(1), Node(2), Node(3)
a.next, b.next, c.next = b, c, b
def has_cycle(head: Node | None) -> bool:
    slow, fast = head, head
    while fast is not None and fast.next is not None:
        slow = slow.next if slow else None
        fast = fast.next.next
        if slow == fast: return True
    return False
print(has_cycle(a), a == a, a == b, b == c, Pair(b, c) == Pair(b, c), Pair(b, c) == Pair(c, b), a in [b, a], [b].index(b))
x, y = Node(1, Node(2)), Node(1, Node(2))
print(x == y, x != y, x == Node(1), [x] == [y], (x, 1) == (y, 1), {1: x} == {1: y})
