# Expected: a range() passed to a function is iterated lazily (or is a small value of its own type).
# Happens: it is converted to a list first, so this needs 8 GB: MemoryError or a long pause for 'takewhile(f, range(10**9))'.
def first(items):
    for x in items: return x
    return -1
print(first(range(100000000)))
