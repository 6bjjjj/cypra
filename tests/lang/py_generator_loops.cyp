# loops over generators: the generator lives with the loop when nobody else knows it
from typing import Iterator

class Tree:
    def __init__(self, value: int, left: "Tree | None" = None, right: "Tree | None" = None):
        self.value = value
        self.left = left
        self.right = right
    def walk(self) -> Iterator[int]:
        if self.left: yield from self.left.walk()
        yield self.value
        if self.right:
            for x in self.right.walk(): yield x

def evens(n: int) -> Iterator[int]:
    i = 0
    while i < n:
        yield i
        i += 2

def words(text: str, sep: str = " ") -> Iterator[tuple[int, str]]:
    start = 0
    for i, c in enumerate(text):
        if c == sep:
            if start < i: yield start, text[start:i]
            start = i + 1
    if start < len(text): yield start, text[start:]

def risky(n: int) -> Iterator[int]:
    try:
        for i in range(n):
            if i == 3: raise ValueError(f"at {i}")
            yield i
    finally: print("done with", n)

def catching(n: int) -> Iterator[str]:
    for i in range(n):
        try:
            if i % 2: raise KeyError(i)
            yield f"even {i}"
        except KeyError: yield f"odd {i}"

def nothing() -> Iterator[int]:
    if False: yield 1

def once(xs: list[int]) -> Iterator[int]:
    while xs: yield xs.pop()

def simple():
    print(sum(evens(11)), list(evens(7)), max(evens(9)), [x * x for x in evens(8)])
    for at, w in words("the quick  brown fox "): print(at, w, end=";")
    print()
    for x in nothing(): print("never", x)
    else: print("nothing came")
    total = 0
    for a in evens(6):
        for b in evens(a + 1):
            if b > 3: break
            total += a * 10 + b
        else: total += 1000
        if a == 2: continue
        total += 1
    print(total)
    for i, x in enumerate(evens(6)): print(i, x, end=" ")
    for x, y in zip(evens(8), catching(3)): print(x, y, end=" ")
    print()

def twice():
    it = evens(9)
    for x in it:
        if x == 4: break
    for x in it: print("rest", x, end=" ")
    print()
    again = evens(5)                    # used up by the first round
    for k in range(3):
        for x in again: print(k, x, end=" ")
    print()
    for k in range(3):
        fresh = evens(k + 2)            # a new one for each round
        for x in fresh: print(k, x, end=" ")
    print()

def errors():
    for n in (2, 5):
        try:
            for x in risky(n): print("got", x)
        except ValueError as e: print("caught", e)
    k = 0
    for x in evens(12):                 # the exceptions of the body do not disturb the generator
        try:
            if x % 4 == 0: raise ValueError("four")
            k += x
        except ValueError: k += 100
        finally: k += 1
    print(k, list(catching(4)))
    it = evens(20)
    for attempt in range(4):
        try:
            for x in it:
                if x % 6 == 4: raise ValueError(str(x))
                print("ok", x, end=" ")
        except ValueError as e: print("stop at", e)

def changes():
    xs = [1, 2, 3]
    for x in once(xs):
        print(x, len(xs), end=" ")
        if x == 2: xs += [7, 8]
    print()
    n = 4
    def local(k: int) -> Iterator[int]:
        for i in range(k): yield i * n
    print([x for x in local(3)], sum(local(n)))
    n = 5
    for x in local(3): print(x, end=" ")
    def recursive(depth: int) -> Iterator[int]:
        if depth > 0:
            for x in recursive(depth - 1): yield x + 1
        yield depth
    print(list(recursive(5)))
    for x in recursive(3):
        for y in recursive(x % 3): print(x, y, end=" ")
    print()

def nested(depth: int) -> int:
    s = 0
    for x in evens(6):
        if depth > 0: s += nested(depth - 1) + x
    return s + 1

tree = Tree(4, Tree(2, Tree(1), Tree(3)), Tree(6, Tree(5), Tree(7)))
for v in tree.walk(): print(v, end=" ")
print(sum(x for x in tree.walk()), any(x > 6 for x in tree.walk()), all(x > 1 for x in tree.walk()))
simple()
twice()
errors()
changes()
print(nested(4))
