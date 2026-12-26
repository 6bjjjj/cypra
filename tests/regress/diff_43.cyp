# expected: "endless specialisation of 'f'" (as for f([x])), or 0 as in Python
# actual: the compiler runs without end: the argument type doubles at every level, so the depth limit is not reached in practice
def f(x, n): return 0 if n == 0 else f((x, x), n - 1)
print(f(1, 3))
