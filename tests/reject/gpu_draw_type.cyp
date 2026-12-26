# error: needs a type
import gpu
from glm import vec4
@fragment
def f(v, light: float) -> vec4: return vec4(light)
print(gpu.glsl(f))
