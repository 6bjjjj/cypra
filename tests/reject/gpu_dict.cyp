# error: cannot be used on the graphics card
@gpu
def f(a: list[int], d: dict[int, int]):
    parallel for i in range(len(a)): a[i] = d[i]
f([1, 2], {0: 1, 1: 2})
