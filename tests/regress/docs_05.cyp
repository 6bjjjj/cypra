# EXPECTED: ('a', 'b') ... each column can be used in a loop, or at least a message that names zip(*rows)
# ACTUAL:   error: cannot loop over a tuple with mixed types. zip(*rows) of a list of tuples is a tuple of lists, so
#           list(zip(*rows)) and 'for col in zip(*rows)' fail when the columns have different types.
rows = [(1, "a"), (2, "b")]
for col in zip(*rows): print(col)
