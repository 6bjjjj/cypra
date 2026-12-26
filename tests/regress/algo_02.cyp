# EXPECTED: prints 1 and [0, 3, 6]: the variables of a generator expression are its own.
# HAPPENS:  error: 'x' may be used before it is assigned (at the inner generator expression, which assigns x itself).
#           Needs all three: an earlier loop that unpacks into x and y, an outer generator expression over y and an inner
#           one over x. Renaming either variable makes it compile.
def f(path):
    n = 0
    for x, y in path: n += x
    print(n)
    return list(sum(x * y for x in range(3)) for y in range(3))
print(f([(1, 0)]))
