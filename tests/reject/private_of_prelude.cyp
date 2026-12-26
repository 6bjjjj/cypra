# error: '_byte' is not defined
# The library has a function of this name for itself. A program must not get it by accident.
def f(v: int) -> u8: return _byte(v)
print(f(7))
