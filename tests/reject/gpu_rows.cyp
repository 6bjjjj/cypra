# error: gpu.array(rows)
@gpu
def f(a: list[list[int]]):
    parallel for i in range(len(a)): a[i][0] = i
f([[1, 2]])
