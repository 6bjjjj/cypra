"""Operators on values that have nothing in common: Python decides when the program runs, and so do .py files here"""
from typing import cast


def add(a, b): return a + b
def sub(a, b): return a - b
def mul(a, b): return a * b
def div(a, b): return a / b
def power(a, b): return a**b
def band(a, b): return a & b
def shift(a, b): return a << b
def less(a, b): return a < b
def most(a, b): return a >= b
def same(a, b): return a == b
def other(a, b): return a != b


def tell(name: str, f) -> None:
    try:
        print(name, f())
    except TypeError as e:
        print(name, "TypeError", e)


tell("1+a", lambda: add(1, "a"))
tell("a+1", lambda: add("a", 1))
tell("[]+1", lambda: add([1], 1))
tell("()+[]", lambda: add((1, 2), [1]))
tell("b+s", lambda: add(b"a", "b"))
tell("1.5-s", lambda: sub(1.5, "b"))
tell("s*1.5", lambda: mul("ab", 1.5))
tell("s*s", lambda: mul("ab", "c"))
tell("s*3", lambda: mul("ab", 3))
tell("s/2", lambda: div("ab", 2))
tell("s**2", lambda: power("ab", 2))
tell("1.5&1", lambda: band(1.5, 1))
tell("1.5<<1", lambda: shift(1.5, 1))
tell("s<1", lambda: less("a", 1))
tell("1<s", lambda: less(1, "a"))
tell("l<1", lambda: less([1], 1))
tell("t<l", lambda: less((1, 2), [1, 2]))
tell("d<1", lambda: less({1: 2}, 1))
tell("s>=1.5", lambda: most("a", 1.5))
print(same("a", 1), same(1, "a"), same([1], (1,)), same({1}, [1]), same(1.5, "x"), other("a", 1), other([1], 1), same("1", 1), same(True, 1), 5 == "5")
print("a" != 1, [1] == 1, (1, 2) == [1, 2], {} == [], cast(int, 4) + 1)


def late(n: int) -> int:
    if n > 1:
        found = n * 2
    return found


print(late(4))
try:
    late(0)
except UnboundLocalError as e:
    print(e)


class Late:
    target: int

    def __init__(self) -> None:
        self.other = 1

    def start(self, n: int) -> int:
        self.target = n
        return self.target + self.other


print(Late().start(3))
1 == 1
