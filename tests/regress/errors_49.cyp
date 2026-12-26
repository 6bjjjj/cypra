# BAD MESSAGE: contradictory counts for '*' and keyword arguments of built-ins and methods.
# expected: len() does not accept '*' unpacking / len() has no parameter 'x'
# actual:   error: len() takes exactly 1 argument (1 given);  "ab".find(*xs): "find() takes at most 2 argument(s) but 1 given"
# Also: "ab".partition(foo=1) and "ab".swapcase(1) name the internal helpers _str_partition() and _str_swapcase()
xs = [[1, 2]]
print(len(*xs))
