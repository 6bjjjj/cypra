# expected: True (Python); 'in' over a constant tuple. A literal on the right side, "a" in ("a", "b"), is accepted.
# happens:  error: 'in' does not work on (str, str)
# Matters more than it looks: a list instead of the tuple is a mutable global, which spawned code may not use.
OK = ("a", "b")
print("a" in OK)
