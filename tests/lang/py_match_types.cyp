# Patterns for the types of the language: what a value is, is known while compiling
def kind(x) -> str:
    match x:
        case bool(): return "a bool"
        case int(n) if n > 100: return f"a large int {n}"
        case int(): return "an int"
        case float(f): return f"a float {f}"
        case str(): return "a text " + str(len(str(x)))
        case list(): return "a list"
        case tuple(): return "a tuple"
        case dict(): return "a dict"
        case set(): return "a set"
        case _: return "something else"
print(kind(True), kind(5), kind(500), kind(2.5), kind("abc"), kind([1]), kind((1, "a")), kind({1: 2}), kind({3}))
def number(x) -> str:
    match x:
        case int() | float(): return "number"
        case _: return "no number"
print(number(1), number(1.5), number("1"))
def maybe(x: int | None) -> str:
    match x:
        case int(n): return f"int {n}"
        case None: return "nothing"
print(maybe(3), maybe(None))
def pair(p) -> str:
    match p:
        case (int(), str(s)): return "int and " + s
        case (str(), str()): return "two texts"
        case _: return "another pair"
print(pair((1, "x")), pair(("a", "b")), pair((1.5, 2)))
class Dog:
    def __init__(self, name: str): self.name = name
def who(x) -> str:
    match x:
        case Dog(name=n): return n
        case str(): return "a text"
        case _: return "?"
print(who(Dog("Rex")), who("s"), who(4))
def gcd(a, b) -> int:
    match (a, b):
        case (int(), int()) if b == 0: return a
        case (int(), int()): return gcd(b, a % b)
        case _: raise ValueError("whole numbers only")
print(gcd(48, 36))
