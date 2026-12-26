import math
from operator import itemgetter, attrgetter, add
from functools import reduce

def total(xs, axis=None, keepdims=False):
    return inner(xs, axis, keepdims)
def inner(xs, axis, keepdims):
    if keepdims:
        return [sum(xs)]
    if axis is None:
        return sum(xs)
    n = 1
    for k in axis:
        n *= k
    return n
print(total([1, 2, 3]), total([1, 2], keepdims=True), total([1, 2], (2, 3)))

rows = [("b", 2, 1.5), ("a", 3, 0.5), ("c", 1, 2.5)]
print(sorted(rows, key=itemgetter(1)), sorted(rows, key=itemgetter(0)), max(rows, key=itemgetter(2)))
print([itemgetter(0, 2)(r) for r in rows], list(map(itemgetter(-1), rows)))
class P:
    def __init__(self, name, age):
        self.name = name
        self.age = age
ps = [P("x", 30), P("y", 20)]
print([p.name for p in sorted(ps, key=attrgetter("age"))], reduce(add, [1, 2, 3]))
print(getattr(ps[0], "name"), getattr(ps[0], "zip", "none"), hasattr(ps[0], "age"), hasattr(ps[0], "x"))
setattr(ps[0], "age", 31)
print(ps[0].age)
class MyErr(Exception):
    pass
class CodeErr(Exception):
    def __init__(self, code, msg):
        super().__init__(msg)
        self.code = code
for make in range(5):
    try:
        if make == 0: raise ValueError("bad", 5)
        if make == 1: raise MyErr(42)
        if make == 2: raise CodeErr(7, "seven")
        if make == 3: raise KeyError("k")
        raise MyErr()
    except CodeErr as e:
        print("code", e.code, e)
    except Exception as e:
        print(type(e).__name__, e, str(e))
f = math.exp
print(f(0.0), list(map(math.sqrt, [4.0, 9.0])))
x = [1, 2]
for i in x:
    pass
i = "text"
for i, w in enumerate(["a", "b"]):
    print(i, w)
row = 5
for row in [[1, 2], [3]]:
    print(row, len(row))
print(row)
d = {"a": 1}
print(d.get("a", 0.5) == 1, d.get("b", 0.5), d.get("b", float("inf")) > 3, d)
def nothing():
    pass
print(nothing())
def first(xs, default=None):
    for x in xs:
        return x
    return default
print(first([1, 2]), first([], "none"), first([]))
def fails():
    raise RuntimeError("always")
try:
    print(fails())
except RuntimeError as e:
    print(e)
