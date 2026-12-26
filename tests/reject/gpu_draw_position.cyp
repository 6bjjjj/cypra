# error: needs the field 'position'
import gpu
from glm import vec2, vec4
struct Out:
    uv: vec2
    n: i32
@vertex
def f(p: vec2) -> Out: return Out(p, 1)
print(gpu.glsl(f))
