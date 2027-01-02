# Python gets go() in the last but one line: what stands before it is no task yet
import python.functools as functools
import python.math as math
ROOT = math.sqrt(16.0)
LIMIT = 7
def work() -> int: return LIMIT
def go(a: int, b: int) -> int:
    t = spawn work()
    return a + b + t.join() - 7
print(functools.reduce(go, [1, 2, 3]))
print(ROOT)
