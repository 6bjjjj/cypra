# for x, y in zip(xs, numbers()): the generator is code of the program that runs between two rounds, and it may change what the loop walks over
from typing import Iterator

class A:
    v: int
    def __init__(self, v: int) -> None: self.v = v
class Box:
    items: list[A]
    def __init__(self, n: int) -> None: self.items = [A(i) for i in range(n)]

def appends(xs: list[int], n: int) -> Iterator[int]:
    for i in range(n):
        xs.append(i * 10)
        yield i
def clears(xs: list[int], at: int) -> Iterator[int]:
    for i in range(6):
        if i == at: xs.clear()
        yield i
def swaps(b: Box) -> Iterator[int]:
    b.items = [A(100), A(200), A(300)]
    yield 5
    b.items.clear()
    yield 6
    yield 7
def wipes(b: Box) -> Iterator[int]:
    yield 1
    b.items.clear()
    yield 2
    yield 3
def drops(d: dict[str, int]) -> Iterator[int]:
    yield 1
    d["a"] = 50
    d["b"] = 60
    yield 2
    yield 3
def count(n: int) -> Iterator[int]:
    for i in range(n): yield i

def grow(xs: list[int]) -> None:
    for x, n in zip(xs, appends(xs, 4)): print("grow", x, n, len(xs))
def clear(xs: list[int], at: int) -> int:
    total = 0
    for x, n in zip(xs, clears(xs, at)):
        total += x * 10 + n
        print("clear", x, n, len(xs))
    return total
def numbered(xs: list[int]) -> None:
    for (i, x), n in zip(enumerate(xs), clears(xs, 2)):
        print("numbered", i, x, n, xs[i] if i < len(xs) else -1)
def backwards(xs: list[int]) -> None:
    for x, n in zip(reversed(xs), clears(xs, 1)): print("backwards", x, n)
def three(xs: list[int], ys: list[int]) -> None:
    for x, n, y in zip(xs, clears(xs, 1), ys): print("three", x, n, y)
def objects() -> None:
    b = Box(3)
    b.items[0].v += 1
    for x, y in zip(b.items, wipes(b)): print("objects", x.v, y)
    b = Box(3)
    for x, y in zip(b.items, swaps(b)): print("another list", x.v, y, len(b.items))
def dicts() -> None:
    d = {"a": 1, "b": 2, "c": 3}
    for (k, v), n in zip(d.items(), drops(d)): print("dict", k, v, n)
def left(xs: list[int]) -> None:
    x = -1
    for x, n in zip(xs, count(2)): pass
    print("left", x)                # x was taken for a third round that never came
def in_generator(xs: list[int], at: int) -> Iterator[tuple[int, int]]:
    for x, n in zip(xs, clears(xs, at)): yield x, n
def total(xs: list[int]) -> int:
    s = 0
    for x, n in zip(xs, appends(xs, 100)): s += x * n
    return s

def main() -> None:
    grow([1])
    grow([1, 2])
    grow([])
    for at in range(4): print(clear([1, 2, 3], at))
    numbered([7, 8, 9])
    backwards([1, 2, 3])
    three([1, 2, 3], [4, 5, 6])
    objects()
    dicts()
    left([1, 2, 3])
    left([1, 2])
    for at in range(3): print(list(in_generator([4, 5, 6], at)))
    xs = [3, 4]
    print([x + n for x, n in zip(xs, appends(xs, 5))], xs)
    print(total([1, 2]))
main()
