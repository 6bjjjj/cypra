# EXPECTED: 23416728348467685 (Python; module-level order does not matter for functions)
# ACTUAL:   line 5: error: 'fast' is not defined. A module variable that is assigned later cannot be used in a function above
#           it, so a memoised recursive function (the use of cache that functools.cyp recommends) cannot be written directly.
from functools import cache
def fib(n: int) -> int: return n if n < 2 else fast(n - 1) + fast(n - 2)
fast = cache(fib)
print(fast(80))
