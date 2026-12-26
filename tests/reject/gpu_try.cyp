# error: graphics card
@gpu
def f(a: list[int]):
    parallel for i in range(len(a)):
        try: a[i] = 10 // a[i]
        except ZeroDivisionError: a[i] = 0
f([1, 2])
