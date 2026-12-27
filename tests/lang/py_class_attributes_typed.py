# In a Python file a class attribute with a type and a mutable value belongs to the class: all objects share it. The fields of a dataclass and what an object stores itself do not.
from dataclasses import dataclass, field
from typing import ClassVar

class Memo:
    cache: dict[int, int] = {}
    calls: list[int] = []
    limit: int = 50
    def fib(self, n: int) -> int:
        if n < 2: return n
        if n not in self.cache:
            self.calls.append(n)
            self.cache[n] = self.fib(n - 1) + self.fib(n - 2)
        return self.cache[n]
print(Memo().fib(10), len(Memo().calls), Memo().fib(12), len(Memo().calls), Memo.cache[5], Memo().calls is Memo.calls)

class Basket:
    items: list[str] = []
    def __init__(self) -> None:
        self.items = []
    def add(self, x: str) -> None: self.items.append(x)
a, b = Basket(), Basket()
a.add("x")
print(a.items, b.items)

class Tree:
    all_names: set[str] = set()
    def __init__(self, name: str) -> None:
        self.name = name
        self.all_names.add(name)
class Oak(Tree):
    pass
Tree("a"); Oak("b"); Tree("a")
print(sorted(Tree.all_names), Oak("c").all_names is Tree.all_names)

@dataclass
class Row:
    cells: list[int] = field(default_factory=list)
    made: ClassVar[list[int]] = []
    def note(self, n: int) -> None: self.made.append(n)
r1, r2 = Row(), Row()
r1.cells.append(1)
r1.note(1)
r2.note(2)
print(r1, r2, Row.made)
