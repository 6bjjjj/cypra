import time
import random
import itertools
import functools
import operator

random.seed(1)
def timeit(f):
    def w(*a, **k):
        t = time.perf_counter()
        r = f(*a, **k)
        dt = time.perf_counter() - t
        assert dt >= 0
        return r
    return w

@timeit
def slow(n):
    return sum(range(n))
print(slow(1000))
print(list(itertools.permutations([1, 2, 3], 2)))
print(list(itertools.combinations("abc", 2)))
print(["".join(p) for p in itertools.product("ab", repeat=2)])
print(list(itertools.chain([1], [2, 3])), list(itertools.accumulate([1, 2, 3, 4])))
for k, g in itertools.groupby(["a", "a", "b", "c", "c"]):
    print(k, len(list(g)), end=" ")
print()
print(list(itertools.islice(itertools.count(10), 3)), list(itertools.zip_longest([1, 2], [3], fillvalue=0)))
data = [("bob", 3), ("al", 1), ("cy", 2)]
print(sorted(data, key=operator.itemgetter(1)), max(data, key=lambda p: p[1]))
print(functools.reduce(operator.mul, [1, 2, 3, 4]))
xs = [5, 3, 8, 1]
print(sorted(xs, key=lambda x: -x), sorted(range(len(xs)), key=xs.__getitem__))
print(sorted(["b", "A", "c"], key=str.lower), sorted("hello", reverse=True))
print(all(x > 0 for x in xs), any(x > 7 for x in xs), sum(x for x in xs if x % 2))
names = ["Zoe", "adam", "Bob"]
names.sort(key=lambda s: (len(s), s.lower()))
print(names)
a = [1, 2, 3]
b = a
c = a[:]
b.append(4)
print(a, c, a is b, a is c, a == c)
print([x if x % 2 else -x for x in range(5)], {x: x ** 2 for x in range(3)}, {x % 3 for x in range(9)})
nested = [[j for j in range(i)] for i in range(4)]
print(nested, sum(nested, []))
s = {1, 2, 3} | {3, 4}
print(s, s & {1, 9}, s - {1}, s ^ {1, 7}, 2 in s)
first, *mid, last = range(6)
print(first, mid, last)
(p, q), r = (1, 2), 3
print(p, q, r)
i = 10
i //= 3; i **= 2; i %= 5
print(i, 7 // -2, -7 % 3, 2 ** 0.5, 1e3, 10 / 5)
print(int("ff", 16), bin(10), hex(255), oct(8), int("101", 2), chr(97), ord("a"))
print(round(2.5), round(3.14159, 2), abs(-3), divmod(17, 5), pow(2, 10, 1000))
print(min(3, 1, 2), max([4, 9, 2]), sum([0.1] * 3))
