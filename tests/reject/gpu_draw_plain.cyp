# error: is not a @vertex or @fragment function
import gpu
def f(x: f32) -> f32: return x
print(gpu.glsl(f))
