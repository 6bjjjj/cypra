# expected (Python): 14 0   -- actual: 14 14; and next(g) is rejected ("next() needs an iterator, not list[int]")
# a generator expression assigned to a variable silently becomes a list: not lazy, not exhausted after use
g = (x * x for x in range(4))
print(sum(g), sum(g))
