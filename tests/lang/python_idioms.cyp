from __future__ import annotations
from typing import List, Optional
from abc import ABC, abstractmethod
class Temp(ABC):
    def __init__(self, c: float): self._c = c
    @property
    def f(self) -> float: return self._c * 9 / 5 + 32
    @f.setter
    def f(self, v: float): self._c = (v - 32) * 5 / 9
t = Temp(100.0)
print(t.f)
t.f = 212
t.f += 9
print(round(t._c, 3), type(t).__name__, t.__class__.__name__)
def add(a, b, c=0): return a + b * c
pair = (2, 3)
print(add(*pair), add(*pair, 4), add(1, *pair))
a = {"x": 1}
print({**a, "y": 2}, {"z": 0, **a}, {**a, **{"x": 5}})
print(format(3.14159, ".2f"), format(42), "a\tb".expandtabs(4), "x1".isidentifier(), "é".isascii(), "Ab Cd".istitle(), "a\nb\r\nc".splitlines(True))
print(sum([0.1] * 10), sum([1, 2, 3]), sum([1.5, 2]), sum([], 5), sum(x / 10 for x in range(5)), sum([float("inf"), 1.0]))
class Tx:
    def __enter__(self): return self
    def __exit__(self, kind, value, tb):
        print("exit", kind, value, tb)
        return kind == "KeyError"
def g(n: int) -> int:
    with Tx() as tx:
        if n == 1: return 10
        if n == 2: raise KeyError("k")
        if n == 3: raise ValueError("v")
        for i in range(3):
            if i == 1: break
        print("body", n)
    return n
for n in range(4):
    try: print(g(n))
    except ValueError as e: print("caught", e)
with Tx(): exit(4)
