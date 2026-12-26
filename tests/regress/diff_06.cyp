# expected (Python): True 2 / True 3 / False 4   -- actual: False 2 / False 3 / True 4
# chained comparison: the first operand (a captured, boxed variable) is read after the call in the second operand.
# `x < g()` alone is right, and so is the same code with a module-level global.
def f():
    x = 1
    def g():
        nonlocal x
        x += 1
        return x
    print(x < g() < 100, x)
    print(x < g() < x + 1, x)
    print(x == g() == x, x)
f()
