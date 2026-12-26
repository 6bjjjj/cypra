# expected (Python): (2, 2, 1)   -- actual: (2, 2, 2)
# keyword arguments written out of parameter order: a plain variable read before a call with side effects is read after it
def k(a, b, c): return (a, b, c)
def m():
    x = 1
    def g():
        nonlocal x
        x += 1
        return x
    print(k(c=x, b=g(), a=x))
m()
