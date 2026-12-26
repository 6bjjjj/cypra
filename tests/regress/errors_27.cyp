# Endless recursion that can be seen while compiling: the message names the function.
def f(x): return f(x)
print(f(1))
