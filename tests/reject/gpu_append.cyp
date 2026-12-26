# error: cannot
@gpu
def f(a: list[int], out: list[int]):
    parallel for i in range(len(a)):
        if a[i] > 1: out.append(a[i])
f([1, 2], [])
