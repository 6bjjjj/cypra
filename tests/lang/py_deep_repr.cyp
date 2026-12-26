# Texts of values that are nested deeply, some of them in a circle
from __future__ import annotations
from dataclasses import dataclass, field

@dataclass
class Node:
    value: int
    next: Node | None = None
    more: list[Node] = field(default_factory=list)

def chain(n: int, end: Node | None) -> Node:
    x = Node(n, end)
    for i in range(n): x = Node(n - i - 1, x)
    return x

def last(x: Node) -> Node:
    while x.next is not None: x = x.next
    return x

class Shy:
    def __init__(self, fails: bool): self.fails = fails
    def __repr__(self) -> str:
        if self.fails: raise ValueError("no")
        return "shy"
@dataclass
class Box:
    shy: Shy | None = None
    next: Box | None = None

def main():
    for n in (10, 63, 64, 65, 100, 150, 250):
        s = repr(chain(n, None))
        print(n, len(s), s.count("Node"), s.count("..."), s[-40:])
    # circles that close at another level each
    for n in (1, 62, 63, 64, 65, 66, 120, 240):
        x = chain(n, None)
        last(x).next = x
        s = str(x)
        print(n, s.count("Node"), s.count("..."), len(s))
        y = chain(n // 2, x)                # the circle begins further down
        s = str(y)
        print(n, s.count("Node"), s.count("..."), len(s))
    # many neighbours at one level, each of them once more
    top = chain(80, None)
    deep = last(top)
    leaf = Node(-1)
    deep.more = [Node(i, leaf, [leaf]) for i in range(300)]
    s = repr(top)
    print(len(s), s.count("Node(value=-1"), s.count("..."))
    deep.more.append(top)
    deep.more.append(deep)
    s = repr([top, top])
    print(len(s), s.count("..."), s[-60:])
    # an exception in the middle: the next text is complete again
    for n in (5, 90, 200):
        x = Box(Shy(n != 90))
        for _ in range(n): x = Box(None, x)
        try: print(len(repr([x, x])))
        except ValueError as e: print("error", e)
    print(len(repr(top)))
main()
