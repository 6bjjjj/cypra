# expected: ['x'] ['y'] and the pairs in order, as Python prints them
# happens:  error: unsupported operand types for '-': list[str] and list[str]
#           and for the second line (remove the first): a value of type set[int] cannot be ordered (no hint to use key= or sorted(d))
a = {"x": {1}, "y": {2}}
b = {"y": {3}}
print(sorted(a.keys() - b.keys()), sorted(a.keys() & b.keys()))
print(sorted(a.items()))
