# A class without a __format__ takes no format specification, and an error in one names the type of the value.
from collections import namedtuple
from dataclasses import dataclass
from enum import Enum
class Plain:
    def __str__(self) -> str: return "plain"
class Own:
    def __format__(self, spec: str) -> str: return f"<{spec}>"
@dataclass
class Data:
    n: int = 1
Point = namedtuple("Point", "x y")
class Color(Enum):
    RED = 1
def tried(x, spec: str) -> str:
    try: return f"{x:{spec}}"
    except (TypeError, ValueError) as e: return f"{type(e).__name__}: {e}"
for spec in ("", ">8", "x"):
    print([tried(Plain(), spec), tried(Own(), spec), tried(Data(), spec), tried(Point(1, 2), spec), tried((1, 2)[0], spec)])
try: print(f"{Plain():>10}")
except TypeError as e: print(e)
print(f"{Plain()} {Plain()!s:>7}| {Color.RED:>10}|", "{:>4}".format("a"), "{!s:>6}".format(Plain()), format(Own(), "q"), format(Plain()))
for v in (True, False):
    print([tried(v, s) for s in ("", "d", "5", "05d", "s", "^7", ".2", "x", "e", "q", "c", ",", "é")])
print([tried(3, s) for s in ("s", "q", ".2")], [tried(2.5, s) for s in ("s", "d", ".2")], [tried("a", s) for s in ("d", "=5", ".0")])
class Money(Plain):
    def __init__(self, n: int) -> None: self.n = n
    def __format__(self, spec: str) -> str: return f"<{self.n}:{spec}>"
class Coin(Money):
    def __format__(self, spec: str) -> str: return "coin" + spec
class Bare(Plain): pass
def shown(p: Plain) -> str:
    try: return f"{p} {p!s} {p:>9}"
    except TypeError as e: return f"{p}: {e}"
print([shown(p) for p in [Plain(), Money(3), Coin(4), Bare()]], "{:x}".format(Coin(1)), format(Money(5), "y"))
