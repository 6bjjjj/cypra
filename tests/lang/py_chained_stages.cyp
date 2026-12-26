# Generators that read from generators with the same code, in every way that could go wrong when the source is asked directly (cgen/gens.rs, next_of)
from typing import Iterator, Optional
import math

def numbers(a: int, b: int) -> Iterator[int]:
    while a < b:
        yield a
        a += 1

def without(source: Iterator[int], p: int) -> Iterator[int]:
    for i in source:
        if i % p != 0: yield i

# 1 the source variable changes while it is read
def switch(source: Iterator[int], other: Iterator[int]) -> Iterator[int]:
    for i in source:
        yield i
        source = other
    for i in source: yield i + 1000
print(1, list(switch(switch(numbers(0, 3), numbers(5, 7)), switch(numbers(10, 12), numbers(20, 22)))))

# 2 a stage that reads its source twice, with break and return
def halves(source: Iterator[int], n: int) -> Iterator[int]:
    k = 0
    for i in source:
        if k == n: break
        yield i
        k += 1
    yield -1
    for i in source:
        if i > 30: return
        yield i * 2
    yield -2
print(2, list(halves(halves(numbers(0, 40), 5), 7)))
g = numbers(0, 50)
print(2, list(halves(halves(g, 3), 2)), list(g))

# 3 errors: caught inside of a stage, in one that runs the same code
def careful(source: Iterator[int], bad: int) -> Iterator[int]:
    seen = 0
    try:
        for i in source:
            seen += 1
            if i == bad: raise ValueError(f"bad {i} after {seen}")
            yield i * seen
    except ValueError as e:
        yield -seen
        print("caught", e, "by", bad)
print(3, list(careful(careful(careful(numbers(1, 12), 5), 9), -3)))
def thrower(source: Iterator[int], bad: int) -> Iterator[int]:
    for i in source:
        if i == bad: raise KeyError(str(bad))
        yield i
t = thrower(thrower(thrower(numbers(0, 9), 4), 6), 8)
got: list[int] = []
try:
    for x in t: got.append(x)
except KeyError as e: print(3, got, e)
print(3, list(t))
def middle(source: Iterator[int], bad: int) -> Iterator[int]:
    while True:
        try:
            for i in source:
                yield i // (i - bad)
            return
        except ZeroDivisionError:
            yield 77
m = middle(middle(numbers(0, 9), 4), 0)
print(3, [next(m) for _ in range(5)], list(m))

# 4 two sources in one loop, both the same code or the same object
def both(a: Iterator[int], b: Iterator[int]) -> Iterator[int]:
    for x, y in zip(a, b): yield x * 100 + y
print(4, list(both(both(numbers(0, 5), numbers(5, 20)), both(numbers(1, 9), numbers(2, 4)))))
s = numbers(0, 9)
print(4, list(both(s, s)), list(s))
s = both(numbers(0, 9), numbers(0, 7))
print(4, list(both(s, s)), list(s))
def pairs(a: Iterator[int]) -> Iterator[int]:
    for i, x in enumerate(a): yield i * x
print(4, list(pairs(pairs(pairs(numbers(3, 9))))))

# 5 kinds of elements
def fl(source: Iterator[float], f: float) -> Iterator[float]:
    for x in source: yield x * f
vals = [0.0, -0.0, float("inf"), float("nan"), 1e308, 5e-324, 0.1]
r = list(fl(fl(fl(iter(vals), -1.0), 10.0), 0.1))
print(5, r, [math.copysign(1.0, x) for x in r if x == x])
def tx(source: Iterator[str], a: str) -> Iterator[str]:
    for w in source:
        yield a + w[::-1]
print(5, list(tx(tx(tx(iter(["سلام", "", "\U0001F600é", "a\0b"]), "ß"), "漢"), "")))
def tu(source: Iterator[tuple[int, str]], k: int) -> Iterator[tuple[int, str]]:
    for n, w in source: yield n * k, w * 2
print(5, list(tu(tu(iter([(2**62, "a"), (-3, "é")]), 1), -1)))
def op(source: Iterator[Optional[int]], k: int) -> Iterator[Optional[int]]:
    for n in source:
        yield None if n is not None and n % k == 0 else n
def some(n: int) -> Iterator[Optional[int]]:
    for i in range(n): yield i
print(5, list(op(op(some(8), 2), 3)))
def bo(source: Iterator[bool]) -> Iterator[bool]:
    for b in source: yield not b
print(5, list(bo(bo(bo(iter([True, False, True]))))))
def li(source: Iterator[list[int]], k: int) -> Iterator[list[int]]:
    for v in source:
        v.append(k)
        yield v
        v.append(-k)
base = [[1], [], [3, 4]]
print(5, [list(v) for v in li(li(iter(base), 7), 8)], base)

# 6 iterators of iterators
def nest(source: Iterator[Iterator[int]], k: int) -> Iterator[Iterator[int]]:
    for g in source: yield without(without(g, k), k + 1)
def three() -> Iterator[Iterator[int]]:
    for i in range(3): yield numbers(i, i + 12)
print(6, [list(g) for g in nest(nest(three(), 2), 5)])

# 7 recursion
def tree(n: int, source: Iterator[int]) -> Iterator[int]:
    if n > 0:
        for x in tree(n - 1, source): yield x + n
        for x in tree(n - 1, numbers(0, n)): yield x * n
    for x in source: yield x
print(7, list(tree(4, numbers(0, 3))))
def deep(n: int) -> Iterator[int]:
    if n == 0: return
    yield n
    s: Iterator[int] = deep(n - 1)
    for x in s: yield x
    yield -n
print(7, list(deep(12)), sum(1 for _ in deep(200)))

# 8 methods and closures
class Stage:
    def __init__(self, k: int): self.k, self.count = k, 0
    def run(self, source: Iterator[int]) -> Iterator[int]:
        for x in source:
            self.count += 1
            yield x + self.k
a, b = Stage(1), Stage(10)
print(8, list(a.run(b.run(a.run(a.run(numbers(0, 4)))))), a.count, b.count)
def closures(k: int) -> list[int]:
    total = 0
    def st(source: Iterator[int], f: int) -> Iterator[int]:
        nonlocal total, k
        for x in source:
            total += x
            k += 1
            yield x * f + k
    r = list(st(st(st(numbers(0, 5), 2), 3), 1))
    return r + [total, k]
print(8, closures(3))

# 9 generator expressions and comprehensions in a stage
def ex(source: Iterator[int], k: int) -> Iterator[int]:
    for x in (y * k for y in source if y != k): yield x
    print("rest", [y for y in source])
print(9, list(ex(ex(numbers(0, 6), 2), 3)))
def whole(source: Iterator[int], k: int) -> Iterator[int]:
    v = [y + k for y in source]
    yield from v
    yield sum(v)
print(9, list(whole(whole(whole(numbers(0, 3), 1), 2), 3)))
def frm(source: Iterator[int], k: int) -> Iterator[int]:
    yield k
    yield from source
    yield -k
c = numbers(0, 2)
for i in range(1, 6): c = frm(c, i * 100)
print(9, list(c))

# 10 the stages remove each other, and are used on
c = numbers(1, 10**6)
stages = [c]
for i in range(2, 60):
    c = without(c, i)
    stages.append(c)
print(10, next(c), next(stages[5]), next(stages[30]), next(c), next(stages[0]), next(c))
stages.clear()
print(10, next(c), next(c))

# 11 same code, other type of the text around it
def gen_pass(source: Iterator[int], log: list[str]) -> Iterator[int]:
    for x in source:
        log.append(f"in {x}")
        yield x
        log.append(f"out {x}")
log: list[str] = []
for x in gen_pass(gen_pass(numbers(0, 3), log), log):
    if x == 1: break
print(11, log[:6])

# 12 what a stage reads is changed by another
data = [1, 2, 3]
def grow(source: Iterator[int], v: list[int]) -> Iterator[int]:
    for x in source:
        if len(v) < 8: v.append(x * 10)
        yield x
print(12, list(grow(grow(iter(data), data), data)), data)

# 13 long and thin: memory and text
def label(source: Iterator[str], n: int) -> Iterator[str]:
    for w in source: yield f"{w}{n % 10}"
def feed(n: int) -> Iterator[str]:
    for i in range(n): yield str(i)
w = feed(300)
for i in range(150): w = label(w, i)
z = 0
for q in w: z += len(q) * (1 + ord(q[0]))
print(13, z)
# 14 the loop variable lives on after the loop
def last(source: Iterator[int], k: int) -> Iterator[int]:
    x = -5
    for x in source:
        if x == k: continue
        yield x
    else: yield x * 1000
    yield x
print(14, list(last(last(numbers(0, 0), 1), 2)), list(last(last(numbers(0, 4), 1), 2)))
# 15 a chain deeper than any depth of putting into one another
c = numbers(0, 3)
for i in range(900): c = frm(c, i) if i % 7 == 3 else without(c, 10**6 + i)
print(15, sum(c))
def mutual_a(source: Iterator[int]) -> Iterator[int]:
    for x in source: yield x + 1
def mutual_b(source: Iterator[int]) -> Iterator[int]:
    for x in source: yield x * 2
c = numbers(0, 4)
for i in range(20): c = mutual_a(c) if i & 1 else mutual_b(c)
print(15, list(c))
