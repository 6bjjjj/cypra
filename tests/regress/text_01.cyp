# missing feature: *args of an un-annotated function with arguments of several types.
# expected: prints ['a', '1', '2.5'] as Python does (the function only formats its arguments)
# happens:  "expected str for parameter 'cells' of row() but got int". print() itself can do it, a user's wrapper cannot
def row(*cells):
    return [str(c) for c in cells]
print(row("a", 1, 2.5))
