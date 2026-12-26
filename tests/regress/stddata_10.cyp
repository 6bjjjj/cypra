# Expected: isinstance(x, Box) is true for Box[int], as for the built-in isinstance(x, list).
# Happens: error: 'Box' takes 1 type argument(s) but 0 given
class Box[T]:
    v: T
def f(x):
    if isinstance(x, Box): return "box"
    else: return "other"
print(f(Box(1)), f(2))
