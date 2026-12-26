# EXPECTED: compile error for each line, as Python raises TypeError
# ACTUAL:   prints 3 and 3: the markers '*' and '/' are accepted and ignored
def f(a, *, b): return a + b
def g(a, b, /): return a + b
print(f(1, 2))
print(g(a=1, b=2))
