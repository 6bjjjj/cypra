# error: the shading language uses it itself
import gpu
from glm import vec2, vec4
struct A:
    position: vec4
    uv: vec2
@fragment
def paint(a: A, sample: f32) -> vec4: return vec4(a.uv, sample, 1)
print(gpu.glsl(paint))
