# EXPECTED: list 6
# ACTUAL:   error: this function returns list[int] here but str elsewhere
def flat(x, depth: int):
    if isinstance(x, list): return "list"
    return x * depth
print(flat([1, 2], 3), flat(2, 3))
