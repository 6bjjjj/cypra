# error: text does not exist on the graphics card
@gpu
def f(a: list[int]):
    parallel for i in range(len(a)):
        s = str(i)
        a[i] = len(s)
f([1, 2])
