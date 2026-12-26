# Grouping by a number of columns that is known at run time only: tuple(...) of any size as a key.
groups = {}
for row in [["a", "b", "1"], ["a", "b", "2"]]:
    groups.setdefault(tuple(row[c] for c in [0, 1]), []).append(row)
print(groups)
