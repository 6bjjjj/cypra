from functools import reduce, partial, cache, lru_cache, cmp_to_key

test "reduce":
    assert reduce(lambda a, b: a * b, [1, 2, 3, 4]) == 24 and reduce(lambda a, b: a + b, "abc") == "abc" and reduce(lambda a, b: a + b, [5]) == 5
    assert reduce(lambda n, w: n + len(w), ["a", "bc"], 10) == 13 and reduce(lambda a, b: a + b, [0][:0], 7) == 7 and reduce(lambda a, b: a - b, range(5)) == -10
    try: reduce(lambda a, b: a + b, [0][:0])
    except TypeError as e: assert str(e) == "reduce() of empty iterable with no initial value"
    else: assert False

test "partial":
    power = partial(lambda b, e: b ** e, 2)
    assert power(10) == 1024 and [partial(lambda a, b: a + b, "x")(c) for c in "yz"] == ["xy", "xz"]

test "cache":
    calls = [0]
    def slow(n: int) -> int:
        calls[0] += 1
        return n * n
    f = cache(slow)
    assert [f(3), f(3), f(4), f(3)] == [9, 9, 16, 9] and calls[0] == 2 and f.hits == 2 and f.misses == 2 and f.cache_len() == 2
    f.cache_clear()
    assert f(3) == 9 and calls[0] == 3 and f.hits == 0

test "lru_cache":
    calls: list[str] = []
    def load(s: str) -> str:
        calls.append(s)
        return s.upper()
    f = lru_cache(load, maxsize=2)
    for c in "abacab": f(c)
    assert calls == ["a", "b", "c", "b"] and f.hits == 2 and f.misses == 4 and f.cache_len() == 2
    @lru_cache(maxsize=0)
    def none(x: int) -> int: return x + 1
    assert none(1) == 2 and none(1) == 2 and none.misses == 2 and none.cache_len() == 0

test "cmp_to_key":
    by_length = cmp_to_key(lambda a, b: len(b) - len(a))
    assert sorted(["a", "ccc", "bb", "dd"], key=by_length) == ["ccc", "bb", "dd", "a"]
    xs = [3, 30, 34, 5, 9]
    xs.sort(key=cmp_to_key(lambda a, b: int(str(b) + str(a)) - int(str(a) + str(b))))
    assert "".join([str(x) for x in xs]) == "9534330" and max([1, 5, 3], key=cmp_to_key(lambda a, b: b - a)) == 1

@cache
def fib(n: int) -> int: return n if n < 2 else fib(n - 1) + fib(n - 2)
@lru_cache
def fib2(n: int) -> int: return n if n < 2 else fib2(n - 1) + fib2(n - 2)
@lru_cache(maxsize=None)
def paths(p: (int, int)) -> int: return 1 if p[0] == 0 or p[1] == 0 else paths((p[0] - 1, p[1])) + paths((p[0], p[1] - 1))
@lru_cache(maxsize=2)
def square(n: int) -> int: return n * n

test "as decorators":
    assert fib(80) == 23416728348467685 and fib.misses == 81 and fib2(80) == 23416728348467685 and fib2.misses == 81
    assert paths((15, 15)) == 155117520 and paths.cache_len() == 255
    assert [square(x) for x in [1, 2, 3, 1, 3]] == [1, 4, 9, 1, 9] and square.hits == 1 and square.misses == 4 and square.cache_len() == 2
