# general decorators, *args, **kwargs, caches
from functools import cache, lru_cache, wraps
from typing import Any

def logged(f):
    @wraps(f)
    def wrapper(*args, **kwargs):
        r = f(*args, **kwargs)
        print("called with", len(args), sorted(kwargs), "->", r)
        return r
    return wrapper

@logged
def add(a, b): return a + b
@logged
def greet(name: str, greeting: str = "hi", times: int = 1) -> str: return " ".join([f"{greeting} {name}"] * times)
@logged
def nothing() -> int: return 7

print(add(1, 2), add("x", "y"), add(1.5, b=2))
print(greet("Ali"), greet("Sara", times=2), greet("Omar", greeting="hello"))
print(nothing())

def retry(times: int):
    def deco(f):
        def wrapper(*args: Any, **kwargs: Any) -> Any:
            for i in range(times):
                try: return f(*args, **kwargs)
                except ValueError as e: print("retry", i, e)
            raise RuntimeError("gave up")
        return wrapper
    return deco
state = [0]
@retry(3)
def flaky(x: int) -> int:
    state[0] += 1
    if state[0] < 3: raise ValueError("no")
    return x * state[0]
print(flaky(10))

@cache
def grid(r: int, c: int) -> int:
    return 1 if r == 0 or c == 0 else grid(r - 1, c) + grid(r, c - 1)
print(grid(15, 15))
@cache
def fib(n): return n if n < 2 else fib(n - 1) + fib(n - 2)
print(fib(80))
@lru_cache(maxsize=None)
def lcs(a: str, b: str) -> int:
    if not a or not b: return 0
    if a[0] == b[0]: return 1 + lcs(a[1:], b[1:])
    return max(lcs(a[1:], b), lcs(a, b[1:]))
print(lcs("the quick brown fox", "a quiet frown of oxen"))
@cache
def config():
    print("loading")
    return {"a": 1}
print(config()["a"], config()["a"])

class Shape:
    def __init__(self, name): self.name = name
    def area(self, *args): return self.total(*args)
    def total(self, *parts): return sum(parts)
print(Shape("s").area(1, 2, 3))
def show(*args, sep=" ", **kw):
    return sep.join(str(a) for a in args) + str(len(kw))
print(show(1, 2, 3), show(1, 2, sep="-", x=5))
def call(f, *args): return f(*args)
print(call(max, 3, 9), call(add, 4, 5), call(lambda a, b, c: a * b + c, 2, 3, 4))
def f0(xs):
    match xs:
        case []: return "e"
        case [a, *r]: return str(a)
        case _: return "?"
print(f0([1]))
