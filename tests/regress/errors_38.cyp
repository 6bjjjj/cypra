# BAD MESSAGE: sum() of strings.
# expected: hint: use "".join(xs).   actual: error: unsupported operand types for '+': int and str; hint: convert with str(x), or use an f-string
print(sum(["a", "b"]))
