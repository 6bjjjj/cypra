# None == x asks the __eq__ of x, x in (a, b) asks the elements, isinstance(True, int) holds, __getattr__ is asked for what an object lacks at that moment, and a & b takes the elements of the smaller set.
from typing import Optional

class Money:
    def __init__(self, v: int) -> None: self.v = v
    def __eq__(self, o: object) -> bool:
        if o is None: return self.v == 0
        if isinstance(o, int): return self.v == o
        return isinstance(o, Money) and self.v == o.v
def find(k: int) -> Optional[Money]: return Money(k) if k else None
z, f = Money(0), Money(5)
print(z == None, f == None, None == z, None == f, z != None, f != None, None != z, f == 5, 5 == f, 5 != f, f != 6)
print(f == find(5), f == find(0), z == find(0), find(0) == z, find(5) == f, find(5) != find(5), find(0) == find(0), find(0) != z)
print([None, find(5)] == [z, f], [find(0)] == [None], z in [find(5), find(0)], z in (find(5), find(0)), (None, 1) == (z, 1))
if z == None: print("z is like None")
if not (f == None): print("f is not")

class Point:
    def __init__(self, x: int) -> None: self.x = x
    def __eq__(self, o: object) -> bool: return isinstance(o, Point) and self.x == o.x
p: Optional[Point] = Point(1)
print(p == None, p != None, None == p, Point(1) == p)
if p != None: print(p.x)

class Loose:
    def __init__(self, v): self.v = v
    def __eq__(self, o): return self.v == o.v
try: print(Loose(1) == Loose(1), Loose(1) == None)
except AttributeError as e: print("AttributeError", e)

log: list[str] = []
class V:
    def __init__(self, n: int) -> None: self.n = n
    def __eq__(self, o: object) -> bool:
        assert isinstance(o, V)
        log.append(f"{self.n}={o.n}")
        return self.n == o.n
    def __hash__(self) -> int: return 1
def show(name: str) -> None:
    print(name, log)
    log.clear()
a, b, c, x = V(1), V(2), V(3), V(2)
xs, t = [a, b, c], (a, b, c)
print(x in xs, x not in xs); show("list")
print(x in (a, b, c)); show("tuple")
print(x in t); show("tuple variable")
print(xs.index(x), xs.count(x)); show("index count")
print((a, b) == (V(1), V(5))); show("tuples")
print(V(1) in {a: 1}); show("dict")

def kind(v) -> str: return "int" if isinstance(v, int) else "text" if isinstance(v, str) else "other"
print(isinstance(True, int), isinstance(True, (int, str)), isinstance(True, bool), isinstance(1, bool), type(True) == int, type(True) == bool, type(1) == int, type(False) in (int, str), type(True) != int)
print(kind(True), kind(3), kind("a"), kind(2.5))

class Lazy:
    def __init__(self) -> None: self.asked = 0
    def __getattr__(self, name: str) -> int:
        self.asked += 1
        if name == "data":
            self.data = 40 + self.asked
            return self.data
        if name == "other": return -1
        raise AttributeError(name)
y = Lazy()
print(y.data, y.data, y.asked, y.other, y.asked)
y.data += 1
print(y.data)
del y.data
print(y.data, y.asked)

class Key:
    def __init__(self, a: int, tag: str) -> None: self.a, self.tag = a, tag
    def __eq__(self, o: object) -> bool: return isinstance(o, Key) and self.a == o.a
    def __hash__(self) -> int: return hash(self.a)
    def __repr__(self) -> str: return f"{self.tag}{self.a}"
s = {Key(1, "a")}
print(s & {Key(1, "b")}, s & {Key(1, "b"), Key(2, "b")}, {Key(1, "b"), Key(2, "b")} & s, s | {Key(1, "c")}, s - {Key(2, "d")}, s.intersection({Key(1, "e")}))
