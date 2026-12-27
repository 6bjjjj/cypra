# combinations(), permutations() and product() take their inputs at the call, += changes the Counter that others hold, and a heap has all of its items while __lt__ runs.
import copy, heapq
from collections import Counter, OrderedDict, defaultdict, deque
from itertools import combinations, combinations_with_replacement, permutations, product
c = Counter("aab"); d = c
c |= Counter("bbb"); print(d, c is d); c &= Counter("abb"); print(d); c -= Counter("abbbb"); print(d, d is c, len(d))
c += Counter("zz"); c += c; print(d); c -= c; print(d)
print(c.get("q"), c.get("q", 5), c["q"], c.pop("q", None), Counter("aa").pop("a"), Counter("ab").pop("z", 3), Counter("aa").get("a"))
try: c.pop("q")
except KeyError as e: print("KeyError", e)
o = OrderedDict(a=1); p = o; o |= {"b": 2}; print(p, p is o)
dd = defaultdict(int, a=1); q = dd; dd |= {"c": 3}; print(dict(q), q is dd)
s = {1}; t = s; s |= {2}; s -= {1}; s ^= {5}; s &= {2, 5}; print(sorted(t), s is t)
x = {"a": 1}; y = x; x |= {"b": 1}; print(y); l = [1]; m = l; l += (2,); l *= 2; print(m); q2 = deque([1]); r = q2; q2 += [2]; print(r)
xs = [1, 2, 3]
g1, g2, g3, g4, g5 = combinations(xs, 2), combinations_with_replacement(xs, 2), permutations(xs), product(xs, repeat=2), product(xs, xs, xs, xs)
pools = [xs] * 5; one, three, six = product(xs), product(xs, "a", xs), product(*pools)
xs.append(9); xs[0] = 0
print(len(list(g1)), len(list(g2)), len(list(g3)), len(list(g4)), len(list(g5)), list(one), len(list(three)), len(list(six)))
print([a + b for a, b in combinations([1, 2, 3], 2)], ["".join(p) for p in permutations("abc", 2)], [x * y for x, y in product([1, 2], [3, 4])], list(product("ab")), next(iter(combinations("abc", 2))))
for bad in (lambda: combinations([1], -1), lambda: permutations([1], -1)):
    try: bad(); print("no error")
    except ValueError as e: print(e)
def nested():
    for a in combinations([1, 2, 3], 2):
        yield from product(a, a)
print(sum(a * b for a, b in nested()), list(combinations([1], 2)), list(combinations([], 0)))
class T:
    def __init__(self, n): self.n = n
    def __lt__(self, o):
        seen.append(len([1 for t in h if t is not None]))
        if 13 in (self.n, o.n) and min(self.n, o.n) < 3: raise ValueError("no order")
        return self.n < o.n
h: list[T] = []; seen: list[int] = []
for k in (5, 3, 8, 7, 4): heapq.heappush(h, T(k))
print([heapq.heappop(h).n for _ in range(2)], heapq.heapreplace(h, T(1)).n, heapq.heappushpop(h, T(6)).n, sorted(t.n for t in h))
try: heapq.heappush(h, T(13)); heapq.heappush(h, T(2)); heapq.heappop(h); heapq.heappop(h)
except ValueError as e: print(e, sorted(t.n for t in h), len(h))
hh = [(3, T(1)), (1, T(2)), (1, T(3))]; heapq.heapify(hh); print([heapq.heappop(hh)[0] for _ in range(3)], heapq.nsmallest(2, [5, 1, 3]), heapq.nlargest(2, "hello"), list(heapq.merge([1, 4], [2, 3])))
print("aaa".rsplit("aa"), "a--b---c".rsplit("--"), "a--b---c".rsplit("--", 1), "abcab".rsplit("ab"), "xx".rsplit("x"), "a b  c ".rsplit(), "aXbXc".rsplit("X"), b"aaa".rsplit(b"aa"), b"a-b".rsplit(b"-"), "".rsplit("a"))
for f in ("partition", "rpartition", "split", "rsplit"):
    try:
        if f == "partition": print("abc".partition(""))
        elif f == "rpartition": print("abc".rpartition(""))
        elif f == "split": print("abc".split(""))
        else: print("abc".rsplit(""))
    except ValueError as e: print(f, e)
class Own:
    def __init__(self, n): self.n = n
    def __deepcopy__(self, memo):
        log.append(self.n)
        if self.n == 99: raise RuntimeError("no copy")
        return Own(self.n + 1)
class Sub(Own): pass
class Box:
    def __init__(self, *a): self.a = list(a); self.up = None
log = []
o1, o2 = Own(1), Sub(5)
b = Box(o1, o2, o1); b.up = b
e = copy.deepcopy(b)
print([i.n for i in e.a], e.a[0] is e.a[2], e.up is e, e is b, log)
print([v.n for v in copy.deepcopy({"a": o1, "b": o2}).values()], copy.deepcopy((o1, [o1]))[1][0].n, copy.deepcopy([1, 2]), copy.deepcopy(o2).n, log)
try: copy.deepcopy([Own(3), Own(99)])
except RuntimeError as err: print(err, log)
many = copy.deepcopy([[Own(i), Own(i)] for i in range(100, 2100)])
print(sum(p[0].n + p[1].n for p in many), len(log))
