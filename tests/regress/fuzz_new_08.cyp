# wrong-result: next(it, default) evaluates the default after advancing the iterator, and only when the iterator is exhausted
# expected (CPython): "1 2 5" then "boom"
# happens:            "1 5"   then "1"
def T(k: int, x: int) -> int:
    print(k, end=" ")
    return x
def boom(x: int) -> int: raise ValueError("boom")
print(next(iter([T(1, 5)]), T(2, 6)))
try: print(next(iter([1]), boom(1)))
except ValueError as e: print(e)
