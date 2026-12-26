# Generators that read from generators which may run the same code: the source is asked directly then (cgen/gens.rs, next_of).
from typing import Iterator

def numbers(start: int, stop: int) -> Iterator[int]:
    i = start
    while i < stop:
        yield i
        i += 1

def without(source: Iterator[int], p: int) -> Iterator[int]:
    for i in source:
        if i % p != 0: yield i

def scaled(source: Iterator[int], f: int) -> Iterator[int]:
    try:
        for i in source: yield i * f
    finally:
        print("scaled is over", f)

def words(source: Iterator[str], tail: str) -> Iterator[str]:
    for w in source:
        yield w + tail
    yield "end" + tail

def letters(s: str) -> Iterator[str]:
    for c in s: yield c

def halves(source: Iterator[float]) -> Iterator[float]:
    for x in source: yield x / 2

def floats(n: int) -> Iterator[float]:
    for i in range(n): yield i + 0.5

def lengths(source: Iterator[str]) -> Iterator[int]:
    for w in source: yield len(w)

def once_more(source: Iterator[int]) -> Iterator[int]:
    last = 0
    for i in source:
        yield i
        last = i
    yield last + 1000

# the sieve, long enough that gcc has to call itself
chain = numbers(2, 10**9)
primes: list[int] = []
for _ in range(300):
    p = next(chain)
    primes.append(p)
    chain = without(chain, p)
print(primes[:10], primes[-1], sum(primes))

# chains that end, also with a stage of another kind in the middle
c = without(scaled(without(without(numbers(0, 50), 2), 3), 5), 7)
print(list(c))
c = numbers(0, 3)
for _ in range(5): c = once_more(c)
print(list(c))
print(list(words(words(words(letters("abc"), "1"), "2"), "3")))
print(list(halves(halves(halves(floats(4))))), sum(lengths(words(letters("xy"), "zz"))))

# an error in a stage in the middle: it and those above are finished, those below go on
low = without(without(numbers(1, 30), 2), 3)
broken = without(low, 0)
top = without(without(broken, 5), 7)
try:
    print(next(top))
except ZeroDivisionError:
    print("ZeroDivisionError")
for name, g in (("top", top), ("broken", broken)):
    try:
        print(name, next(g))
    except StopIteration:
        print(name, "is finished")
print(next(low), next(low), list(low))

# two readers of one source, and a source that somebody else read before
shared = numbers(0, 20)
a = without(shared, 2)
b = without(shared, 3)
print(next(a), next(b), next(a), next(b), list(a), list(b))

# a stage that is closed early, and one that is thrown away half read
half = without(without(numbers(0, 100), 2), 3)
for x in half:
    if x > 20: break
print(x, next(half))
