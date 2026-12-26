# Names for types as Python programs write them
from collections.abc import Callable
from typing import Generic, Optional, TypeAlias, TypeVar

T = TypeVar("T")
K = TypeVar("K", bound=int)
Matrix = list[list[int]]
Point = tuple[float, float]
Table = dict[str, Matrix]
Step = Callable[[int], int]
Maybe: TypeAlias = Optional[int]

def first(xs: list[T]) -> T: return xs[0]
def swap(p: tuple[T, K]) -> tuple[K, T]: return (p[1], p[0])
def trace(m: Matrix) -> int: return sum(m[i][i] for i in range(len(m)))
def twice(f: Step, x: int) -> int: return f(f(x))
def far(a: Point, b: Point) -> float: return abs(a[0] - b[0]) + abs(a[1] - b[1])
def half(n: int) -> Maybe: return n // 2 if n % 2 == 0 else None

class Stack(Generic[T]):
    def __init__(self) -> None: self.items: list[T] = []
    def push(self, x: T) -> None: self.items.append(x)
    def pop(self) -> T: return self.items.pop()
    def map(self, f: Callable[[T], K]) -> list[K]: return [f(x) for x in self.items]

t: Table = {"unit": [[1, 0], [0, 1]]}
print(first([3, 4]), first(["a"]), swap(("x", 2)), trace(t["unit"]), twice(lambda x: x * 3, 2), far((0.0, 1.0), (2.0, 3.5)), half(4), half(5))
s = Stack[int]()
s.push(4)
s.push(5)
print(s.map(lambda x: x + 1), s.pop())
Numbers = [1, 2]
print(Numbers[0])
