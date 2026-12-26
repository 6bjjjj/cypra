# BAD MESSAGE: type(x) == int.
# expected: hint: use isinstance(x, int), or type(x) == "int".   actual: error: cannot compare str == function int
x = 5
if type(x) == int: print("int")
