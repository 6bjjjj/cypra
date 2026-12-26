# rejects-valid: same cause as bug_14 when the function returns a value
# expected: prints -1 7
# happens:  error: 'index' can reach its end without returning a value
def index(x, ys: list[int]) -> int:
    for y in ys:
        if isinstance(x, int): return y
    return -1
print(index(1, []), index(1, [7]))
