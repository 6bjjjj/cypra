def f(x): raise TypeError("no")
def g():
    b = f(2)
    print("not reached")
try:
    g()
except TypeError as e: print("caught", e)
try:
    c = f(3)
    print("not reached")
except TypeError as e: print("caught", e)
a = f(1)
