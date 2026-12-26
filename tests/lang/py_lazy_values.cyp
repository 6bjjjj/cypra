# map, filter, zip, enumerate and reversed as values are iterators: they run when an element is asked for, once, and also without an end.
from itertools import count, takewhile, islice, dropwhile, chain, accumulate, filterfalse, pairwise, zip_longest
from typing import Iterator
def g(n: int):
    for i in range(n):
        print("g", i, end=" ")
        yield i
    print("end", end=" ")
def first(it):
    for x in it: return x
def twice(it) -> tuple[int, int]: return sum(it), sum(it)
def doubled(xs: list[int]) -> Iterator[int]: return map(lambda q: q * 2, xs)
it = filter(lambda q: q > 0, g(3))
print("made")
print(next(it), list(it), list(it))
m = map(lambda q: q + 1, g(3))
print(next(m), [x for x in m], next(m, -1))
e = enumerate(g(3), start=5)
print(next(e), next(e))
z = zip(g(3), "abc")
print(next(z), list(z))
r = reversed([1, 2, 3])
print(next(r), sum(r), sum(r))
print(first(filter(None, count())), first(map(str, count(7))), first(zip(count(), count(1))), first(enumerate(count(3))))
print(next(filter(lambda q: q % 7 == 6, count())), next(map(abs, iter([-5, 1]))))
print(twice(map(int, "123")), twice([1, 2]), twice(filter(None, [0, 4])))
print(list(doubled([1, 2])), sorted(doubled([3, 1])), max(doubled([3, 1])), next(doubled([4])))
print(max(takewhile(lambda q: q < 2, filter(None, g(9)))))
print(next(chain(filter(None, g(3)), g(2))), list(islice(filter(None, g(9)), 1)), next(accumulate(map(abs, g(3)))))
print(next(dropwhile(lambda q: q < 1, map(abs, g(5)))), next(filterfalse(None, map(abs, g(3)))), next(pairwise(map(abs, g(9)))))
a, b = map(int, "3 4".split())
c, *d = map(int, "5 6 7".split())
print(a, b, c, d, [*map(str, [1, 2])], *map(str, [3]), {*map(abs, [-1, 1])}, "-".join(map(str, [1, 2])), tuple(map(abs, [-3])), dict(zip("ab", [1, 2])), set(map(abs, [-1])))
xs, k = [1, 2], 1
later = map(lambda q: q * k, xs)
k = 10
xs.append(3)
print(list(later))
fs = [map(lambda q: q + i, [1, 2]) for i in range(2)]
print([list(f) for f in fs])
xs += map(int, "45")
xs.extend(filter(None, [0, 6]))
xs[:2] = map(abs, [-9])
print(xs, 9 in map(abs, [-9]), sum(map(abs, xs)), any(map(bool, [0, 1])), all(map(bool, [0, 1])))
class Box:
    def __init__(self, items): self.items = list(items)
print(Box(map(abs, [-1])).items)
def gen():
    yield from map(abs, [-1, -2])
    yield from filter(None, [0, 3])
print([str(x) for x in gen()])
for x in reversed(list(map(abs, [-1, -2]))): print(x, end=" ")
print()
