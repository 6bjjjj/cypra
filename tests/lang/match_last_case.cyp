# The last case of a match that covers everything needs no test, but only where the tests before it leave nothing else
import json

enum Side: Left, Right
enum Two:
    A(n: int)
    B(s: str)
enum Nest:
    One(t: Two)
    Pair(a: Two?, b: Side)
    Not

class JSONDecoder(json.JSONDecoder): pass       # has the name of its base class
class Animal:
    name: str
class Dog(Animal):
    legs: int = 4

def side(s: Side) -> int:
    match s:
        case Left: return 1
        case Right: return 2
def two(t: Two) -> str:
    match t:
        case B(s): return "b" + s
        case A(n): return f"a{n}"
def guarded(t: Two) -> str:
    match t:
        case A(n) if n > 5: return "big"
        case B(s) if s == "": return "empty"
        case A(n): return f"small {n}"
        case B(s) if len(s) > 3: return "long"
        case B(s): return "short " + s
def nest(x: Nest) -> str:
    match x:
        case Not: return "not"
        case One(A(n)): return f"one a{n}"
        case Pair(None, Left): return "none left"
        case Pair(None, Right): return "none right"
        case Pair(B(s), _): return "pair " + s
        case One(B(s)): return "one b" + s
        case Pair(A(n), d): return f"pair {n} {d}"
def maybe(t: Two?) -> str:
    match t:
        case A(n): return f"a{n}"
        case None: return "none"
        case B(s): return "b" + s
def both(a: Side, b: bool) -> str:
    match (a, b):
        case (Left, True): return "lt"
        case (Right, _): return "r"
        case (Left, False): return "lf"
def decoder(d: json.JSONDecoder) -> str:
    match d:
        case JSONDecoder(): return "mine"
    return "json's"
def animal(a: Animal) -> str:
    match a:
        case Dog(name=n, legs=3): return f"{n} has three legs"
        case Dog(name=n): return f"dog {n}"
        case Animal(name=n): return f"animal {n}"
def size(xs: list[int]) -> str:
    match xs:
        case []: return "empty"
        case [x, *rest]: return f"{x} and {len(rest)}"
def number(n: int) -> str:
    match n:
        case 1: return "one"
        case 2 | 3: return "few"
    return "many"
def tests():
    for x in (Two.A(1), Two.B("x")):
        match x:
            case A(n): yield n
            case B(s): yield len(s)

print(side(Side.Left), side(Side.Right), two(Two.A(3)), two(Two.B("z")))
print([guarded(t) for t in (Two.A(9), Two.A(2), Two.B(""), Two.B("abcd"), Two.B("ab"))])
print([nest(x) for x in (Nest.Not, Nest.One(Two.A(1)), Nest.One(Two.B("q")), Nest.Pair(None, Side.Left), Nest.Pair(None, Side.Right), Nest.Pair(Two.B("s"), Side.Left), Nest.Pair(Two.A(7), Side.Right))])
print(maybe(None), maybe(Two.A(0)), maybe(Two.B("")), both(Side.Left, True), both(Side.Left, False), both(Side.Right, True))
print(decoder(JSONDecoder()), decoder(json.JSONDecoder()), animal(Dog("rex", 3)), animal(Dog("max")), animal(Animal("cat")))
print(size([]), size([4, 5]), number(1), number(3), number(4), list(tests()))
