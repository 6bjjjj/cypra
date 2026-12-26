from functools import cache, lru_cache
@cache
def fib(n: int) -> int:
    return n if n < 2 else fib(n - 1) + fib(n - 2)
print(fib(80))
@lru_cache(maxsize=50)
def sq(n: int) -> int:
    print("computing", n)
    return n * n
print(sq(4), sq(4), sq.hits)
def twice(f):
    return lambda x: f(f(x))
@twice
def inc(x: int) -> int: return x + 1
print(inc(5))
@twice
def dbl(x): return x * 2
print(dbl(3))
registry: dict[str, fn(int) -> int] = {}
def register(name: str):
    def add(f: fn(int) -> int):
        registry[name] = f
        return f
    return add
@register("neg")
def neg(x: int) -> int: return -x
@register("sqr")
@twice
def sqr(x: int) -> int: return x * x
print(neg(3), registry["neg"](4), registry["sqr"](3), sorted(registry))
def main():
    @twice
    def local(x: int) -> int: return x + 10
    print(local(1))
main()
