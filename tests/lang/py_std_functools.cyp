import functools
from functools import lru_cache, cache, cached_property, total_ordering, reduce, cmp_to_key, partial
@lru_cache(maxsize=None)
def fib(n):
    if n < 2: return n
    return fib(n - 1) + fib(n - 2)
print(fib(50), fib.cache_info())
@lru_cache
def grid(m, n):
    if m == 1 or n == 1: return 1
    return grid(m - 1, n) + grid(m, n - 1)
print(grid(10, 10), grid.cache_info())
@cache
def fact(n: int) -> int: return n * fact(n - 1) if n else 1
print(fact(10), fact.cache_info())
class Circle:
    def __init__(self, r): self.r = r
    @cached_property
    def area(self):
        print("computing")
        return 3 * self.r ** 2
    @functools.cached_property
    def names(self): return ["a", "b"]
c = Circle(2)
print(c.area, c.area, c.names, len(c.names))
@total_ordering
class Version:
    def __init__(self, text): self.parts = [int(x) for x in text.split(".")]
    def __eq__(self, other): return self.parts == other.parts
    def __lt__(self, other): return self.parts < other.parts
    def __repr__(self): return ".".join(map(str, self.parts))
v = [Version("1.10"), Version("1.2"), Version("1.9.1")]
print(sorted(v), max(v), v[0] >= v[1], v[1] <= v[0], v[0] != v[2])
print(reduce(lambda a, b: a * b, range(1, 6)), reduce(lambda a, b: a + b, ["x", "y"], ">"), sorted([3, 1, 2], key=cmp_to_key(lambda a, b: b - a)))
