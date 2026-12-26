# @cache and @lru_cache on a function inside of another one that calls itself: every call of the outer function has a table of its own
import functools
from functools import cache, lru_cache
calls = [0]
def fib(n: int) -> list[int]:
    @functools.cache
    def term(i: int) -> int:
        calls[0] += 1
        if i < 2: return i
        return term(i - 1) + term(i - 2)
    return [term(i) for i in range(n)]
print(fib(60)[-1], calls[0], fib(5), calls[0])
def grid(w: int, h: int, wall):
    @lru_cache(maxsize=None)
    def go(a, b):
        if a < 0 or b < 0 or (a, b) in wall: return 0
        if a == 0 and b == 0: return 1
        return go(a - 1, b) + go(a, b - 1)
    return go(w, h)
print(grid(15, 15, set()), grid(3, 3, {(1, 1)}))
def change(coins: list[int], n: int) -> int:
    @cache
    def ways(left: int, k: int) -> int:
        if left == 0: return 1
        if left < 0 or k == len(coins): return 0
        return ways(left - coins[k], k) + ways(left, k + 1)
    return ways(n, 0)
print(change([1, 5, 10, 25, 50], 300))
@cache
def outside(n): return n if n < 2 else outside(n - 1) + outside(n - 2)
print(outside(80))
