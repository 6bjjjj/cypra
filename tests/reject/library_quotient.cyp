# error: '__quotient' is not defined
def f(x: float, y: float) -> float: return __quotient(x, y)     # only numpy divides without the test for zero
print(f(1.0, 0.0))
