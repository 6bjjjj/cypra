# error: this reads elements of 'a' that other iterations of the parallel loop may write
@gpu
def f(a: list[int]):
    parallel for i in range(1, len(a)): a[i] = a[i - 1] + 1
f([1, 2])
