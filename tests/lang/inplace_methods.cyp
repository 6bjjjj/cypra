struct V:
    x: int
    def __add__(self, o: int) -> V:
        print("add", o)
        return V(self.x + o)
    def __iadd__(self, o: int) -> V:
        print("iadd", o)
        return V(self.x + o)
class C:
    v: V
    _items: list[int] = []
    def __getitem__(self, k: int) -> V: return self.v
    def __setitem__(self, k: int, v: V): self.v = v
    @property
    def w(self) -> V: return self.v
    @w.setter
    def w(self, v: V): self.v = v
    @property
    def items(self) -> list[int]: return self._items
    @items.setter
    def items(self, v: list[int]):
        print("set", v)
        self._items = v
class D:
    d: dict[str, list[int]]
    def __getitem__(self, k: str) -> list[int]: return self.d[k]
    def __setitem__(self, k: str, v: list[int]):
        print("setitem", k, v)
        self.d[k] = v
c = C(V(1))
v = c[0]
v += 5
c[0] += 5
c.v += 5
c.w += 5
xs = [V(1)]
xs[0] += 5
print(c.v.x, xs[0].x)
old = c.items
c.items += [1, 2]
c.items += [3]
print(old is c.items, old)
d = D({"a": [1]})
one = d["a"]
d["a"] += [2, 3]
print(one, one is d["a"])
struct N:
    d: list[int]
    f: float
    def __eq__(self, o: N) -> bool: return False
a = N([1, 2], float("nan"))
b = N([1, 2], float("nan"))
e = a
print(a is b, a is a, a is e, a is not b, a.d is b.d, a == a)
q: N? = a
r: N? = None
print(q is a, r is q, r is r, r is None)
flags = [i % 3 == 0 for i in range(20)]
out = [False] * 20
for i in range(20): out[i] = not flags[i]
print(sum(1 for x in out if x), out[:5])
n = 0
for i in range(len(flags)):
    if not flags[i]: n += 1
print(n)
