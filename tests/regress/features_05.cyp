# EXPECTED: ok integer overflow (twice)
# ACTUAL:   prints 1: a parameter reused as a loop variable is assumed to be small/non-negative before the loop too. Also xs[i] with i = -1 there raises IndexError
@noinline
def g(i: int) -> int:
    r = i + i
    for i in range(3): r += i
    return r
@noinline
def h(i: int, n: int) -> int:
    t = 0
    if n > 0: t = i * 1000
    for i in range(n): t += i
    return t
try:
    print(g(9223372036854775807), "expected OverflowError")
except OverflowError as e: print("ok", e)
try:
    print(h(9223372036854775807, 2), "expected OverflowError")
except OverflowError as e: print("ok", e)
