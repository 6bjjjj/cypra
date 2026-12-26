# error: only means something in a @fragment function
import gpu
@gpu
def f(a: list[int]):
    parallel for i in range(len(a)):
        if a[i] > 1: gpu.discard()
        a[i] = 1
f([1, 2])
