# A value that may be None, compared with a number of another kind: None first, then what is there
def maybe(n: int) -> int | None: return n if n else None
def real(n: int) -> float | None: return float(n) if n else None
def flag(n: int) -> bool | None: return bool(n - 1) if n else None
def text(n: int) -> str | None: return "x" if n else None
print(maybe(1) == 1.0, 1.0 == maybe(1), maybe(0) == 1.0, maybe(2) != 2.0, maybe(0) != 1.0)
print(maybe(1) == real(1), real(0) == maybe(0), maybe(0) == real(1), maybe(2) == real(0), maybe(2) != real(2))
print(flag(2) == 1, flag(0) == 0, flag(1) == maybe(0), flag(2) == maybe(1), flag(0) == maybe(0))
print(2 ** 53 + 1 == float(2 ** 53), maybe(2 ** 53 + 1) == float(2 ** 53), maybe(2 ** 53) == float(2 ** 53))
print(maybe(1) in (1.0, 2.5), maybe(0) in (1.0, 2.5), maybe(3) in (1.0, 2.5), maybe(0) in (text(0), 1), maybe(1) not in (1.0, "x"))
t = (1.0, "x", 2.5, None, True)
print(maybe(1) in t, maybe(0) in t, t.count(maybe(1)), t.count(maybe(0)), t.count(maybe(7)), t.index(maybe(1)), t.index(maybe(0)), t.count(text(1)))
v = (1.5, "x")
print(v.count(maybe(2)), maybe(2) in v, v.count(text(1)), v.index(text(1)))
x = maybe(1)
print(x == 1.0, x)
calls = []
def noted(n: int) -> int | None:
    calls.append(n)
    return n if n else None
print(noted(1) == float(len(calls)), noted(0) == float(len(calls)), noted(3) == real(len(calls)), calls)
# elements that are containers or objects
w = ([1, 2], [1.0, 2.0], (1, 2), (1.0, 2.0))
print(w.count([1, 2]), w.count((1, 2)), (1, 2) in w, [1, 2] in w, w.index((1.0, 2.0)), [1.0, 2.5] in w)
class A: pass
class B(A): pass
b = B()
def up(x: A) -> A: return x
u = (b, 1, up(b))
print(up(b) in u, u.count(up(b)), u.count(b), u.index(up(b)), u.count(up(A())))
d = {"x": 1, "y": 2}
print(d.keys() == {1, 2}, d.keys() != {1}, {1, 2} == d.keys(), {1: "a"}.keys() == {1.0}, d.items() == {1})
import json
doc = json.loads('{"l": [1, 2], "d": {"k": 1}, "a": 1, "b": null}')
print([1, 2] in (doc["l"], 5), [1, 3] in (doc["l"], 5), {"k": 1} in (5, doc["d"]), maybe(0) in (doc["b"], 5), maybe(0) == text(0), maybe(1) == text(1))
# and with a value of another kind: equal only when both are None
def some(n: int) -> list[int] | None: return [n] if n else None
def table(n: int) -> dict[str, int] | None: return {"a": n} if n else None
print(some(0) in (maybe(0), 1), some(1) in (maybe(0), 1), (maybe(0), table(0), 2).count(some(0)), (maybe(1), table(0), 2).index(some(0)))
print(some(1) in ([1], maybe(0)), table(1) in (maybe(1), {"a": 1}), some(0) in ([1], 2), some(0) == maybe(0), some(0) != table(0), some(1) == 1, maybe(0) == [1], some(1) != {1})
