# error: gpu.Random(seed, i)
import random
@gpu
def f(a: list[f32]):
    parallel for i in range(len(a)): a[i] = f32(random.random())
f([f32(0)])
