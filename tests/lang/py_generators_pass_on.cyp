# `yield from` hands on what is thrown into a generator, a loop that yields does not; close() ends both, and reports what the inner one raises.
from typing import Iterator
from contextlib import contextmanager
log: list[str] = []
def show(name: str) -> None:
    print(name, log)
    log.clear()
def inner(n: int) -> Iterator[int]:
    k = 0
    while k < n:
        try:
            yield k
            k += 1
        except ValueError as e:
            log.append(f"again {e}")
            k = 0
        except KeyError:
            log.append("stop")
            return
        finally: log.append(f"f{k}")
def middle(n: int) -> Iterator[int]:
    yield from inner(n)
    log.append("between")
    yield from inner(1)
def outer(n: int) -> Iterator[int]:
    it = inner(n)
    yield 100
    yield from it
    yield from [7, 8]
    yield from (x * 2 for x in inner(2))
def by_hand(n: int) -> Iterator[int]:
    for x in inner(n): yield x
g = middle(3)
print(next(g), next(g), g.throw(ValueError("v")), next(g), g.throw(KeyError()), next(g, -1))
show("middle")
g = outer(2)
print(next(g), next(g), g.throw(ValueError("w")), next(g), next(g))
try: g.throw(OSError("in a list"))
except OSError as e: print("OSError", e)
print(next(g, -1))
show("outer")
g = outer(2)
print(next(g), next(g), next(g), next(g), next(g), next(g))
try: g.throw(ValueError("in an expression"))
except ValueError as e: print("ValueError", e)
show("expression")
g = by_hand(3)
next(g)
try: g.throw(ValueError("x"))
except ValueError as e: print("not handed on", e)
show("by hand")
g = middle(2)
try: g.throw(ValueError("early"))
except ValueError as e: print("not started", e)
print(next(g, -1))
g = middle(2)
next(g)
g.close()
print(next(g, -1))
show("close")
def bad() -> Iterator[int]:
    try: yield 1
    finally: raise KeyError("lost")
def passes() -> Iterator[int]:
    yield from bad()
g = passes()
next(g)
try: g.close()
except KeyError as e: print("KeyError", e)
@contextmanager
def scope(name: str) -> Iterator[str]:
    log.append("+" + name)
    try: yield name
    except ValueError as e: log.append(f"seen {e}")
    finally: log.append("-" + name)
@contextmanager
def handed(a: str) -> Iterator[str]:
    with scope(a) as x: yield from named(x)
def named(a: str) -> Iterator[str]:
    try: yield a
    except KeyError as e: log.append(f"named {e}")
with handed("h") as s: raise KeyError("k")
with handed("i") as s: raise ValueError(s)
show("with")
def deep(n: int) -> Iterator[int]:
    try:
        if n: yield from deep(n - 1)
        else:
            while True: yield 1
    except ValueError:
        log.append(f"passes {n}")
        raise
    except IndexError: yield 50
    finally: log.append(f"done {n}")
g = deep(3)
print(next(g), g.throw(IndexError()), next(g, 5))
show("deep")
g = deep(2)
next(g)
try: g.throw(ValueError("up"))
except ValueError as e: print(e)
show("deep error")
# the end of a generator that waits in `yield from it` is the end of `it`, also when others know it; iterators that are no generators go on
def numbers() -> Iterator[int]:
    yield 1
    yield 2
    yield 3
def after(it: Iterator[int]) -> Iterator[int]:
    try:
        yield from it
        yield 9
    finally: log.append("after")
def ends() -> None:
    a = numbers()
    for x in after(a): break
    print(next(a, -1))
    b = numbers()
    for x in by_loop(b): break
    print(next(b, -1))
    c = iter([1, 2, 3])
    for x in after(c): break
    d = after(c)
    next(d)
    try: d.throw(ValueError("c has no throw"))
    except ValueError as e: print(e)
    print(next(c, -1))
    e = zip([1, 2], [3, 4])
    for p in pairs(e): break
    print(next(e))
    f = (x * 2 for x in [1, 2])
    for x in after(f): break
    print(next(f, -1))
    g = after(inner(3))
    next(g)
    g.close()
    h = inner(4)
    k = after(after(h))
    next(k)
    k.close()
    print(next(h, -1))
def by_loop(it: Iterator[int]) -> Iterator[int]:
    for x in it: yield x
def pairs(it: Iterator[tuple[int, int]]) -> Iterator[tuple[int, int]]:
    yield from it
ends()
show("known by others")
