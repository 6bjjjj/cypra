# REJECTS VALID: "cannot settle the types of this module's variables; add annotations" at 1:1, far from the cause.
# expected: prints 0 (Python)
# Also inside a function, and for max(xs, default=0) with xs = [] that gets its element type later.
a = 1
b = 2
print(min([], default=0))
