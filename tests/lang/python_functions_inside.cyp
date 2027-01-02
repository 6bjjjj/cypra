# A function can only be given to Python on its own
import python.builtins as b
def one() -> int: return 1
def two() -> int: return 2
print(b.callable(one))
fs = [one, two]
print(b.len(fs))
