# error: while checking g(S, S) for this call
struct S:
    a: int
def f(x, y): return x < y
def g(x, y): return f(x, y)
print(g(S(1), S(2)))
