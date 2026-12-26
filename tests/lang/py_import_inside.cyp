# Imports inside of functions and blocks
import sys
try:
    import no_such_module_anywhere as fast
    HAS = True
except ImportError:
    fast = None
    HAS = False
try:
    from math import gcd
except ImportError:
    def gcd(a: int, b: int) -> int: return a if b == 0 else gcd(b, a % b)
def circle(r: float) -> float:
    from math import pi, sqrt
    return sqrt(pi * r * r)
def pick(n: int) -> int:
    import random
    random.seed(n)
    return random.randrange(1) + n
class Clock:
    def tick(self) -> int:
        import itertools as it
        return sum(it.islice(it.count(3), 4))
def late(n: int) -> str:
    if n > 0:
        import textwrap
        return textwrap.fill("some words that need two lines", 20)
    return ""
print(HAS, fast is None, gcd(12, 18), round(circle(2.0), 6), pick(5), Clock().tick())
print(late(1), late(0) == "")
def shadow() -> int:
    itertools = 5 # a variable of the function
    return itertools
print(shadow())
if __name__ == "__main__":
    import doctest
    from collections import Counter
    print(doctest.ELLIPSIS)
    print(Counter("abca").most_common(1), len(sys.argv) > 0)
