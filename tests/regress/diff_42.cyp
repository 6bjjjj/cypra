# expected (Python): [5, 7, 9]   (or a compile error with a hint)
# actual: the COMPILER never ends, also with `cypra check`. Every range/zip/enumerate/reversed call that check/stmts.rs sources() does not
# match ('*' argument, keyword argument, wrong argument count) recurses for ever: zip(*m), range(*a), zip(), range(), range(1, 2, 3, 4),
# enumerate(a, 1, 2), zip(a, b, strict=True), reversed(a, b).
m = [[1, 2, 3], [4, 5, 6]]
print([sum(c) for c in zip(*m)])
