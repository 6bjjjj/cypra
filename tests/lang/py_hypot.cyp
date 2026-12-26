# hypot() and dist() to the last bit: every digit of 6000 results goes into a checksum.
from math import hypot, dist, inf, nan
state = 12345
def number() -> float:
    global state
    state = (state * 1103515245 + 12345) % 2147483648
    e = state // 65536 % 13 - 6
    state = (state * 1103515245 + 12345) % 2147483648
    x = (state / 2147483648 - 0.5) * 2
    return x * 10.0 ** e
def check(name: str, f):
    h = 7
    for i in range(2000):
        for c in repr(f()): h = (h * 31 + ord(c)) % 1000000007
    print(name, h)
check("two", lambda: hypot(number(), number()))
check("three", lambda: hypot(number(), number(), number()))
check("four", lambda: hypot(number(), number(), number(), number()))
check("dist", lambda: dist([number(), number(), number()], [number(), number(), number()]))
print(hypot(3.0, 4.0), hypot(), hypot(-2.5), hypot(1e200, 1e200), hypot(3e-320, 4e-320), hypot(5e-324, 0.0), hypot(1e-310, 1e-310, 1e-310), hypot(0.0, 0.0), hypot(1.7e308, 1.7e308))
print(hypot(nan, inf), hypot(inf, 1.0), hypot(nan, 1.0), hypot(1.0, nan, 2.0), hypot(1.0, -inf, nan), dist((1.0, 2.0), (4.0, 6.0)), dist((0.0,), (-1.5,)))
