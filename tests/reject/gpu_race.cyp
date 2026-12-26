# error: two iterations of the parallel loop may write the same element of 'a'
@gpu
def f(a: list[int], k: list[int]):
    parallel for i in range(len(k)): a[k[i]] = i
f([1, 2], [0, 0])
