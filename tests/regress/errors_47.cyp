# zip(*rows), the usual way to transpose a matrix in Python: every column is a tuple.
rows = [[1, 2], [3, 4]]
for col in zip(*rows): print(col)
