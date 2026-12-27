# A variable, list, dict or set of the base class holds objects of subclasses: each object answers truth, text, comparison, order, hash, `in` and `op=` with the special methods of its own class.
from typing import Iterator, Optional
import heapq

# truth: a __bool__ or __len__ that only subclasses have
class Base:
    pass
class Off(Base):
    def __bool__(self) -> bool: return False
class Empty(Base):
    def __len__(self) -> int: return 0
class Full(Empty):
    def __bool__(self) -> bool: return True
class Sized:
    def __init__(self, n: int) -> None: self.n = n
    def __len__(self) -> int: return self.n
class Always(Sized):
    def __bool__(self) -> bool: return True
class Double(Sized):
    def __len__(self) -> int: return self.n * 2
def state(x: Base) -> str: return "on" if x else "off"
def maybe(x: Optional[Base]) -> bool: return bool(x)
xs: list[Base] = [Base(), Off(), Empty(), Full()]
print([state(x) for x in xs], [bool(x) for x in xs], [not x for x in xs], any(xs[1:3]), all(xs), len(list(filter(None, xs))))
print([maybe(x) for x in xs], maybe(None), [1 if x and xs else 0 for x in xs], (Off() or xs[0]) is xs[0])
sizes: list[Sized] = [Sized(0), Always(0), Double(0), Double(2)]
print([bool(s) for s in sizes], [len(s) for s in sizes])
while xs and not xs[-1]: xs.pop()
print(len(xs))

# text: __str__, __repr__ and __format__ at different levels
class Text:
    def __repr__(self) -> str: return "Text()"
class A(Text):
    def __str__(self) -> str: return "a-str"
class B(Text):
    def __repr__(self) -> str: return "b-repr"
class C(A):
    def __repr__(self) -> str: return "c-repr"
    def __format__(self, spec: str) -> str: return f"fmt[{spec}]"
ts: list[Text] = [Text(), A(), B(), C()]
for x in ts:
    print(x, repr(x), str(x), [x], (x,), {1: x}, f"{x}|{x!r}|{x!s}", "%s %r" % (x, x), "{}".format(x), format(x), format(x, ""))
print(ts, f"{ts[3]:>5}", format(ts[3], "abc"))
try: print(f"{ts[1]:>5}")
except TypeError as e: print("TypeError", e)
def shown(x: Optional[Text]) -> str: return f"{x}"
print(shown(None), shown(ts[3]), shown(ts[1]))

# == and != : the base has nothing, or a subclass has another one
class Val(Base):
    def __init__(self, n: int) -> None: self.n = n
    def __eq__(self, o: object) -> bool: return isinstance(o, Val) and self.n == o.n
    def __hash__(self) -> int: return self.n
class Odd(Val):
    def __ne__(self, o: object) -> bool: return True
def same(a: Base, b: Base) -> str: return f"{a == b} {a != b}"
b0 = Base()
print(same(b0, b0), same(b0, Base()), same(Val(1), Val(1)), same(Val(1), b0), same(b0, Val(1)), same(Odd(1), Odd(1)), same(Val(1), Odd(1)))
vs: list[Base] = [b0, Val(2), Val(3)]
print(Val(2) in vs, vs.count(Val(2)), vs.index(Val(3)), vs == [b0, Val(2), Val(3)], vs != [b0, Val(2), Val(4)], (vs[0], vs[1]) == (b0, Val(2)))
vs.remove(Val(2))
print(len(vs), {"k": vs[1]} == {"k": Val(3)})
def two(a: Optional[Base], b: Optional[Base]) -> bool: return a == b
print(two(None, None), two(Val(1), None), two(None, Val(1)), two(Val(1), Val(1)), two(Val(1), b0))

# code without types that only fits its own class: another object is told apart when the program runs
class Animal:
    def __init__(self, name: str) -> None: self.name = name
class Dog(Animal):
    def __init__(self, name: str, breed: str) -> None:
        super().__init__(name)
        self.breed = breed
    def __eq__(self, other): return self.name == other.name and self.breed == other.breed
pets: list[Animal] = [Dog("rex", "x"), Dog("max", "y")]
print(Dog("max", "y") in pets, pets.index(Dog("max", "y")), Dog("max", "z") in pets, pets == [Dog("rex", "x"), Dog("max", "y")])
pets.append(Animal("tom"))
print(Dog("max", "z") in pets, pets.count(Dog("rex", "x")), pets == [pets[0], pets[1], Animal("tom")])
try: print(Dog("tom", "x") in pets)
except AttributeError as e: print("AttributeError", e)
class Rev(Animal):
    def __lt__(self, o: "Rev") -> bool: return self.name > o.name
    def __eq__(self, o: "Rev") -> bool: return self.tail() == o.tail()
    def tail(self) -> str: return self.name[1:]
def less(a: Animal, b: Rev) -> str:
    try: return f"{a == b} {a != b}"
    except AttributeError as e: return f"AttributeError {e}"
print(less(Rev("abc"), Rev("xbc")), less(Rev("abc"), Rev("xyz")), less(Animal("abc"), Rev("xbc")), Rev("b") < Rev("a"))

# order: sort, min, max, bisect and heapq
class Job:
    def __init__(self, n: int) -> None: self.n = n
    def __lt__(self, o: "Job") -> bool: return self.n < o.n
class Late(Job):
    def __lt__(self, o: Job) -> bool: return -self.n < o.n
jobs: list[Job] = [Job(3), Late(9), Job(1), Job(2)]
print([j.n for j in sorted(jobs)], min(jobs).n, jobs[1] < jobs[0], jobs[0] < jobs[1], sorted([(0, jobs[1]), (0, jobs[0])])[0][1].n)
heap: list[Job] = []
for j in jobs: heapq.heappush(heap, j)
print([heapq.heappop(heap).n for _ in range(4)])

# dict and set
class Key:
    def __init__(self, n: int) -> None: self.n = n
    def __eq__(self, o: object) -> bool: return self is o
    def __hash__(self) -> int: return 1
class Named(Key):
    def __eq__(self, o: object) -> bool: return isinstance(o, Key) and self.n == o.n
    def __hash__(self) -> int: return 1
d: dict[Key, str] = {Named(1): "a", Key(2): "b"}
print(Named(1) in d, d.get(Named(1), "none"), Key(2) in d, len(d))
d[Named(1)] = "c"
s: set[Key] = {Named(3), Named(3), Key(4), Key(4)}
print(len(d), d[Named(1)], len(s))
class Node: pass
class Leaf(Node):
    def __init__(self, v: int) -> None: self.v = v
    def __eq__(self, o: object) -> bool: return isinstance(o, Leaf) and o.v == self.v
    def __hash__(self) -> int: return hash(self.v)
class Bare(Leaf):
    def __eq__(self, o: object) -> bool: return False
seen: dict[Node, int] = {}
for n in [Leaf(1), Node(), Leaf(1), Leaf(2)]: seen[n] = seen.get(n, 0) + 1
print(sorted(seen.values()), hash(Leaf(5)) == hash(5))
def store(n: Node) -> str:
    try:
        seen[n] = 1
        return "stored"
    except TypeError as e: return str(e)
print(store(Leaf(7)), store(Node()), store(Bare(8)), len(seen))

# in
class Bag:
    def __init__(self, xs: list[int]) -> None: self.xs = xs
    def __iter__(self) -> Iterator[int]: return iter(self.xs)
class Any(Bag):
    def __contains__(self, v: int) -> bool: return True
def has(b: Bag, v: int) -> bool: return v in b
print(has(Bag([1]), 1), has(Bag([1]), 2), has(Any([1]), 2), 5 not in Bag([5]), [x for x in Any([7])])

# op=
class Vec:
    def __init__(self, x: int) -> None: self.x = x
    def __add__(self, o: int) -> "Vec": return Vec(self.x + o)
    def __mul__(self, o: int) -> "Vec": return Vec(self.x * o)
class Buf(Vec):
    def __iadd__(self, o: int) -> "Buf":
        self.x += o * 100
        return self
def grow(v: Vec) -> tuple[int, bool]:
    old = v
    v += 1
    return v.x, v is old
class Holder:
    def __init__(self, v: Vec) -> None: self.v = v
h, vecs = Holder(Buf(1)), [Vec(1), Buf(1)]
print(grow(Vec(1)), grow(Buf(1)))
h.v += 2
h.v *= 2
vecs[0] += 5
vecs[1] += 5
print(h.v.x, [v.x for v in vecs])
