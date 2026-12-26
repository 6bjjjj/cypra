"""Annotations are comments in Python: those that are not true change nothing (this is a .py file; in .cyp files they are errors)"""
from __future__ import annotations
from dataclasses import dataclass


@dataclass
class Node:
    value: int
    left: Node | None = None
    right: Node | None = None


class Item:
    def __init__(self, name: str, price: int = None) -> None:
        self.name = name
        self.price = price
        self.next: Item = None


class Bag:
    def __init__(self, items: list[int] = None):
        self.items: list[int] = items or []
        self.last: int = None

    def add(self, x: int) -> int:
        self.items.append(x)
        self.last = x

    def find(self, x: int) -> int:
        for i, y in enumerate(self.items):
            if x == y:
                return i
        return None


def show(x: int) -> str:
    return f"<{x}>"


def depth(node: Node) -> int:
    if node is None:
        return 0
    return 1 + max(depth(node.left), depth(node.right))


def first(xs: list[int]) -> int:
    if not xs:
        return None
    return xs[0]


def total(*xs: int) -> int:
    return sum(len(x) for x in xs)


def grow() -> list[int]:
    names: list[int] = []
    names.append("a")
    names.append("b")
    count: int = "two"
    size: int = 3
    size = "three"
    return [count, size, *names]


root = Node(1)
root.left = Node(2)
root.left.right = Node(3)
root.left.right.left = Node(4)
print(depth(root), depth(None), root.left.right.value)
try:
    root.right.left = Node(5)
except AttributeError as e:
    print(e)
try:
    print(root.right.value)
except AttributeError as e:
    print(e)
print(show(1), show("a"), show([1, 2]), show(None), first([]), first([4]), total("ab", "cde"), grow())
a, b = Item("pen"), Item("book", 12)
a.next = b
print(a.price, b.price, a.next.name, b.next)
bag = Bag()
print(bag.last, bag.add(4), bag.add(7), bag.find(7), bag.find(1), bag.last, Bag([1, 2]).items)
