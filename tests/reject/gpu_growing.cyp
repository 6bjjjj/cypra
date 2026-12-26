# error: cannot be
@gpu
def f(a: list[int]):
    parallel for i in range(len(a)):
        xs = [k * 2 for k in range(i)]
        a[i] = len(xs)
f([1, 2])
