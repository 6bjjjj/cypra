# error: 'print' cannot run on the graphics card
@gpu
def f(a: list[int]):
    parallel for i in range(len(a)): print(a[i])
f([1, 2])
