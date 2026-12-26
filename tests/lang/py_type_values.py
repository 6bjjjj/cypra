"""type(x) as a value in a .py file: it prints, compares and names like Python's"""
from collections import Counter, deque


class Node:
    pass


class Leaf(Node):
    pass


def numbers():
    yield 1


def check(x) -> str:
    if type(x) == int:
        return "an int"
    if type(x) is str or type(x) in (list, tuple):
        return "a sequence"
    return f"Expected int, found {type(x)}"


print(type(1), type(1.5), type("a"), type(b"a"), type(True), type(None))
print(type([1]), type((1, 2)), type({1: 2}), type({1}), type(Node()), type(numbers()), type(check), type(ValueError("x")))
print(type(deque([1])), type(Counter("a")), type(tuple([1])))
print(type([1]).__name__, type((1, 2)).__name__, type(Leaf()).__name__, type(1) == type(2), type(1) != type("a"), type([1]) == type(["a"]))
print(f"{type(1)}|{type('a')!r}|", str(type(1.5)), repr(type([])), "found " + str(type(3)))
t = type(5)
print(t, t.__name__, [type(x) for x in (1, 2)])
for n in (Node(), Leaf()):
    print(type(n), type(n).__name__)
print(check(1), check("a"), check([1]), check(1.5), check({}))
e = None
print(type(e), {type(x).__name__ for x in [1, 2]})
try:
    raise KeyError("k")
except Exception as err:
    print(type(err), type(err).__name__)
