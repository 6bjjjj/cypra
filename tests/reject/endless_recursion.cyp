# error: 'f' never returns: its recursion has no end
def f(x): return f(x)
print(f(1))
