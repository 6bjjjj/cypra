# A generator that nobody holds any more is closed at once: behind the loop, the call or the function that was the last to use it.
from typing import Callable, Iterable, Iterator, Optional
from contextlib import contextmanager
import itertools
log: list[str] = []
def note(x) -> None: log.append(str(x))
def show(name: str) -> None:
    print(name, log)
    log.clear()
def count(n: int) -> Iterator[int]:
    try:
        for k in range(n): yield k
    finally: note(f"end {n}")
def plain(it: Iterator[int]) -> Iterator[int]:
    for x in it: yield x * 10
def loud(it: Iterator[int]) -> Iterator[int]:
    try:
        for x in it: yield x + 5
    finally: note("loud")
def take(it: Iterator[int], n: int) -> Iterator[int]:
    for x in it:
        if n == 0: return
        n -= 1
        yield x
def first(it: Iterable[int]) -> int:
    for x in it: return x
    return -1

# ---- loops
def loops() -> int:
    for x in count(2):
        if x == 0: continue
        break
    show("break")
    for x in plain(count(3)): break
    for x in loud(plain(count(4))): break
    show("chains")
    for x in take(count(5), 1): note(x)
    else: note("else")
    show("take")
    for a, b in zip(count(6), count(7)): break
    for i, x in enumerate(count(8)): break
    show("zip")
    for x in count(9):
        for y in count(10):
            if y == 1: return x + y
    return 0
print(loops())
show("return")
def raises(k: int) -> None:
    for x in count(3):
        if x == k: raise ValueError(str(k))
for k in range(4):
    try: raises(k)
    except ValueError as e: note(f"handler {e}")
show("raise")

# ---- recursion, methods, functions
class Node:
    def __init__(self, v: int, left: "Optional[Node]" = None, right: "Optional[Node]" = None) -> None: self.v, self.left, self.right = v, left, right
def walk(n: Optional[Node]) -> Iterator[int]:
    if n is None: return
    note(f"open {n.v}")
    try:
        for x in walk(n.left): yield x
        yield n.v
        yield from walk(n.right)
    finally: note(f"close {n.v}")
tree = Node(4, Node(2, Node(1), Node(3)), Node(5))
for x in walk(tree):
    if x == 3: break
show("tree")
print(list(walk(tree)))
show("whole tree")
class Source:
    def rows(self) -> Iterator[int]:
        note("open base")
        try:
            yield 1
            yield 2
        finally: note("close base")
    def __iter__(self) -> Iterator[int]: return self.rows()
class File(Source):
    def rows(self) -> Iterator[int]:
        note("open file")
        try:
            for x in super().rows(): yield x * 10
        finally: note("close file")
def head(s: Source) -> int:
    for x in s.rows(): return x
    return -1
print(head(Source()), head(File()))
show("versions of a method")
for s in (Source(), File()):
    for x in s: break
show("__iter__")
class Sink:
    def take(self, it: Iterator[int]) -> int: return next(it, -1)
class Two(Sink):
    def take(self, it: Iterator[int]) -> int: return next(it, -1) + next(it, -1)
print([s.take(count(3)) for s in (Sink(), Two())], [s.take(loud(count(k + 4))) for k, s in enumerate((Sink(), Two()))])
show("arguments of a method")
def ticks() -> Iterator[int]:
    n = 0
    while True:
        try: yield n
        except GeneratorExit:
            note(f"stopped at {n}")
            raise
        n += 1
for x in ticks():
    if x == 3: break
show("GeneratorExit")
def rows(n: int) -> Iterator[int]: return count(n)
def pipe(n: int) -> Iterator[int]: return plain(count(n))
def started(n: int) -> Iterator[int]:
    g = count(n)
    next(g)
    return g
def pick(k: int) -> Iterator[int]: return count(k) if k > 2 else plain(count(k))
for x in rows(2): break
for x in pipe(3): break
for x in started(4): break
for x in pick(1): break
for x in pick(3): break
def of(f: Callable[[int], Iterator[int]]) -> None:
    for x in f(5): break
of(count)
show("made by functions")

# ---- calls
print(next(count(1)), next(plain(count(2))), next(count(0), 7), first(count(3)), first(loud(count(4))))
show("calls")
print(any(x == 1 for x in count(3)), 1 in count(4), any(count(5)), all(count(6)), sum(count(3)), sum(1 for x in itertools.islice(count(9), 2)))
show("built in")
print(first(map(abs, count(4))), first(x + 1 for x in count(2)), next(zip(count(5), count(6))))
show("expressions")

# ---- variables
def local() -> str:
    g = count(3)
    next(g)
    return f"r{len(log)}"
print(local())
show("end of the function")
def again() -> None:
    for k in range(2):
        g = count(k + 2)
        next(g)
        note(f"round {k}")
    note("out")
    h: Optional[Iterator[int]] = count(4)
    if h: next(h)
    h = None
    note("none")
    d = count(5)
    next(d)
    del d
    note("deleted")
again()
show("another value")
def pipeline() -> None:
    for k in range(3):
        it = count(k + 2)
        jt = loud(it)
        next(jt)
        if k == 1: continue
        note(k)
    note("out")
pipeline()
show("held by another one")
def values() -> None:
    e = enumerate(count(2))
    z = zip(count(3), count(4))
    print(next(e), next(z))
    note("made")
values()
show("values")
def not_started() -> None:
    g = count(3)
    h = loud(started(4))
    note("nothing runs in g and h")
not_started()
show("not started")
def used_twice() -> None:
    g = count(3)
    for x in g:
        if x == 1: break
    for x in g: note(x)
used_twice()
show("used twice")

# ---- those that somebody still holds stay open
def kept(box: list[Iterator[int]]) -> None:
    g = count(5)
    next(g)
    box.append(g)
box: list[Iterator[int]] = []
kept(box)
class Holder:
    def __init__(self, it: Iterator[int]) -> None: self.it = it
    def more(self) -> int: return next(self.it)
h = Holder(count(6))
def shared(n: int) -> Callable[[], int]:
    g = count(n)
    next(g)
    return lambda: next(g)
f = shared(7)
print(next(box[0]), h.more(), h.more(), f(), f())
def alias() -> None:
    a = count(4)
    b = a
    a = count(5)
    print(next(b), next(b), next(a))
    for x in b: note(x)
    for x in a: note(x)
alias()
show("kept")

# ---- with
@contextmanager
def scope(name: str) -> Iterator[str]:
    note("+" + name)
    try: yield name
    finally: note("-" + name)
def guarded(n: int) -> Iterator[int]:
    with scope("all"):
        for k in range(n):
            with scope(f"r{k}"): yield k
for x in guarded(3):
    if x == 1: break
show("with")
a, b = count(8), count(9)
print(next(a), next(b))
a = count(2)
print(next(a))
show("variables of the module")
def last() -> Iterator[int]:
    try: yield 1
    finally: print("the end of the program")
g = last()
print(next(g))
