# error: does not understand this
@gpu(fast=True)
def f(a: list[int]):
    parallel for i in range(len(a)): a[i] = 1
f([1, 2])
