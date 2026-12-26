# error: a whole array cannot be used at once
import gpu
@gpu
def f(a: gpu.Array[f32], b: gpu.Array[f32]):
    parallel for i in range(len(a)): b[i] = a[i] / a.sum()
f(gpu.zeros(3), gpu.zeros(3))
